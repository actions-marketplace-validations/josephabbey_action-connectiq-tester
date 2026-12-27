#!/bin/bash

#retrieve parameters
DEVICE_ID=${1:-fenix7}
CERTIFICATE_PATH=$2
SETTINGS_PATH=$3
TYPECHECK_LEVEL=${4:-3}
MODE=${5:-test}
APP_TIMEOUT=${6:-30}
LOG_PATTERN=$7

#fail if one of the commands fails
#BUG it's not possible to set this flag, as monkeydo returns a non-zero exit code even when tests succeed
#set -e

#kill child processes when this script exits
trap 'pids=$(jobs -p); [[ -n $pids ]] && kill $pids 2>/dev/null || true' EXIT

#info displays a message passed as a parameter or reads it from stdin
function info {
	#retrieve message from the parameter
	if [[ -n $1 ]]
	then
		message="$1"
		echo -e "$message"
	#or read the message directly
	else
		while read -r message
		do
			info "$message"
		done
	fi
}

#validate typecheck level
case "$TYPECHECK_LEVEL" in
	0|1|2|3)
		;;
	*)
		info "Invalid typecheck level [$TYPECHECK_LEVEL]! Expected one of: 0, 1, 2, 3."
		exit 1
		;;
esac

#validate settings file if provided
if [[ -n $SETTINGS_PATH ]] && [[ ! -f $SETTINGS_PATH ]]
then
	info "Settings file [$SETTINGS_PATH] not found!"
	exit 1
fi

#validate mode
case "$MODE" in
	test|app)
		;;
	*)
		info "Invalid mode [$MODE]! Expected one of: test, app."
		exit 1
		;;
esac

if [[ $MODE == app ]]
then
	#validate timeout
	if [[ ! $APP_TIMEOUT =~ ^[1-9][0-9]*$ ]]
	then
		info "Invalid timeout [$APP_TIMEOUT]! Expected a positive integer number of seconds."
		exit 1
	fi

	#validate log pattern
	if [[ -n $LOG_PATTERN ]]
	then
		grep -Eq -- "$LOG_PATTERN" /dev/null 2>/dev/null
		pattern_result=$?
		if [[ $pattern_result -eq 2 ]]
		then
			info "Invalid log pattern [$LOG_PATTERN]!"
			exit 1
		fi
	fi
fi

#generate temporary certificate if required
if [[ -z $CERTIFICATE_PATH ]]
then
	info "Generating temporary certificate..."
	openssl genrsa -out /tmp/key.pem 4096 && openssl pkcs8 -topk8 -inform PEM -outform DER -in /tmp/key.pem -out /tmp/key.der -nocrypt
	CERTIFICATE_PATH=/tmp/key.der
fi

#compile application
info "Compiling application with typecheck level [$TYPECHECK_LEVEL]..."
compile_args=(-f monkey.jungle -d "$DEVICE_ID" -o bin/app.prg -y "$CERTIFICATE_PATH" -l "$TYPECHECK_LEVEL")
if [[ $MODE == test ]]
then
	compile_args+=(-t)
fi
if [[ $MODE == app ]]
then
	compile_args+=(--release)
fi

if ! monkeyc "${compile_args[@]}"; then
	info "Compilation failed!"
	exit 1
fi

#check if the compiler produced a resulting program file
if [[ ! -f bin/app.prg ]]; then
	info "Compilation failed!"
	exit 1
fi

#in app mode, make the simulator launch applications in normal mode rather than glance mode
if [[ $MODE == app ]]
then
	info "Configuring simulator to launch applications in normal mode..."
	SIMULATOR_INI="$HOME/.Garmin/ConnectIQ/simulator.ini"
	mkdir -p "$(dirname "$SIMULATOR_INI")"
	if [[ -f "$SIMULATOR_INI" ]]
	then
		sed -i '/^Glance=/d' "$SIMULATOR_INI"
	fi
	echo "Glance=0" >> "$SIMULATOR_INI"
fi

#create a fake display and run the simulator
info "Launching simulator..."

export DISPLAY=:1
Xvfb "$DISPLAY" -screen 0 1280x1024x24 &

simulator > /dev/null 2>&1 &

#let time for the simulator to start
sleep 5

#load settings file into the simulator if provided
if [[ -n $SETTINGS_PATH ]]
then
	info "Loading settings file [$SETTINGS_PATH]..."
	#run a nonexistent test first so the simulator registers the app and initializes APP.SET
	#otherwise the simulator overwrites any pre-placed APP.SET with default property values on first launch
	monkeydo bin/app.prg "$DEVICE_ID" -t __connectiq_tester_init_settings__ > /dev/null 2>&1
	mkdir -p /tmp/com.garmin.connectiq/GARMIN/APPS/SETTINGS
	cp "$SETTINGS_PATH" /tmp/com.garmin.connectiq/GARMIN/APPS/SETTINGS/APP.SET
fi

#run the application without the test suite
if [[ $MODE == app ]]
then
	info "Running application for up to ${APP_TIMEOUT}s..."
	if [[ -n $LOG_PATTERN ]]
	then
		info "Waiting for log pattern [$LOG_PATTERN]..."
	fi

	app_result_file=/tmp/app.log
	: > "$app_result_file"

	timeout --signal=TERM --kill-after=5 "$APP_TIMEOUT" monkeydo bin/app.prg "$DEVICE_ID" > "$app_result_file" 2>&1 &
	run_pid=$!

	matched=false
	while kill -0 "$run_pid" 2>/dev/null
	do
		if [[ -n $LOG_PATTERN ]] && grep -Eq -- "$LOG_PATTERN" "$app_result_file" 2>/dev/null
		then
			matched=true
			info "Log matched pattern [$LOG_PATTERN], stopping application..."
			kill "$run_pid" 2>/dev/null || true
			break
		fi
		sleep 0.2
	done

	wait "$run_pid" 2>/dev/null
	rc=$?

	#in any case, print the result
	info < "$app_result_file"

	if [[ $matched == true ]]
	then
		info "Success! Log matched pattern [$LOG_PATTERN]."
		exit 0
	fi

	if [[ $rc -eq 2 ]] || grep -q "Encountered an app crash." "$app_result_file" 2>/dev/null
	then
		info "Failure! Application crashed."
		exit 1
	fi

	#the pattern may have been logged just before the application stopped
	if [[ -n $LOG_PATTERN ]] && grep -Eq -- "$LOG_PATTERN" "$app_result_file" 2>/dev/null
	then
		info "Success! Log matched pattern [$LOG_PATTERN]."
		exit 0
	fi

	if [[ $rc -eq 124 ]]
	then
		if [[ -n $LOG_PATTERN ]]
		then
			info "Failure! Log pattern [$LOG_PATTERN] was not matched before timeout."
			exit 1
		fi
		info "Success! Application ran for [$APP_TIMEOUT]s without crashing."
		exit 0
	fi

	if [[ $rc -ne 0 ]]
	then
		info "Failure! Application exited with code [$rc]."
		exit 1
	fi

	if [[ -n $LOG_PATTERN ]]
	then
		info "Failure! Log pattern [$LOG_PATTERN] was not matched before the application exited."
		exit 1
	fi

	info "Success! Application exited normally."
	exit 0
fi

#run tests
info "Running tests..."

#monkeydo exit code is always 1 even when tests succeed!
#we need to collect the stdout of the test to check the result
result_file=/tmp/result.txt
monkeydo bin/app.prg "$DEVICE_ID" -t > $result_file

#in any case, print the result
info < $result_file

#retrieve the last line of the result starting with PASSED or FAILED
result=$(tail -1 $result_file)

if [[ $result == PASSED* ]]
then
	info "Success!"
	exit 0
else
	info "Failure!"
	exit 1
fi
