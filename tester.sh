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

active_pgid=""

#stop the active monkeydo process group and any other background jobs
function cleanup {
	if [[ -n $active_pgid ]]
	then
		kill -TERM -- "-$active_pgid" 2>/dev/null || true
		sleep 0.1
		kill -KILL -- "-$active_pgid" 2>/dev/null || true
		active_pgid=""
	fi
	pids=$(jobs -p)
	[[ -n $pids ]] && kill $pids 2>/dev/null || true
}
trap cleanup EXIT

#start a command in its own process group so the whole process tree can be stopped reliably
#the resulting process group id is stored in started_pgid
function start_process_group {
	local log_file=$1
	shift
	: > "$log_file"
	setsid "$@" > "$log_file" 2>&1 &
	started_pgid=$!
	active_pgid=$started_pgid
}

#stop a process group started by start_process_group
function stop_process_group {
	local pgid=$1
	[[ -n $pgid ]] || return 0

	kill -TERM -- "-$pgid" 2>/dev/null || true
	local i
	for i in $(seq 1 10)
	do
		if ! kill -0 -- "-$pgid" 2>/dev/null
		then
			break
		fi
		sleep 0.1
	done
	kill -KILL -- "-$pgid" 2>/dev/null || true
	wait "$pgid" 2>/dev/null || true
	if [[ $active_pgid == "$pgid" ]]
	then
		active_pgid=""
	fi
}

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
	settings_dir=/tmp/com.garmin.connectiq/GARMIN/APPS/SETTINGS
	settings_file="$settings_dir/APP.SET"
	rm -f "$settings_file"
	init_attempts=${CIQ_INIT_ATTEMPTS:-3}
	init_timeout=${CIQ_INIT_TIMEOUT:-60}
	init_log=/tmp/init.log
	init_ok=false
	attempt=1
	while (( attempt <= init_attempts ))
	do
		info "Initializing application settings (attempt $attempt/$init_attempts)..."
		start_process_group "$init_log" monkeydo bin/app.prg "$DEVICE_ID" -t __connectiq_tester_init_settings__
		init_pid=$started_pgid
		start_seconds=$SECONDS
		init_timed_out=false
		while kill -0 "$init_pid" 2>/dev/null
		do
			if (( SECONDS - start_seconds >= init_timeout ))
			then
				init_timed_out=true
				info "Settings initialization timed out after ${init_timeout}s; stopping and retrying..."
				break
			fi
			sleep 0.2
		done
		if kill -0 "$init_pid" 2>/dev/null
		then
			stop_process_group "$init_pid"
		else
			wait "$init_pid" 2>/dev/null || true
			#clean up any stray child processes left in the group
			stop_process_group "$init_pid"
		fi
		#give the simulator a moment to finish writing APP.SET
		for _ in $(seq 1 10)
		do
			[[ -f "$settings_file" ]] && break
			sleep 0.2
		done
		#A natural exit keeps the original behaviour (including apps that do not create APP.SET).
		#A stalled launch only counts as successful if it did manage to initialize APP.SET.
		if [[ -f "$settings_file" ]] || [[ $init_timed_out != true ]]
		then
			init_ok=true
			break
		fi
		if [[ -s "$init_log" ]]
		then
			info "Settings initialization output:"
			info < "$init_log"
		fi
		((attempt++))
		sleep 1
	done

	if [[ $init_ok != true ]]
	then
		info "Failure! Application settings were not initialized after $init_attempts attempt(s)."
		exit 1
	fi
	mkdir -p "$settings_dir"
	cp "$SETTINGS_PATH" "$settings_file"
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
	app_attempts=${CIQ_APP_ATTEMPTS:-3}
	app_succeeded=false
	attempt=1
	while (( attempt <= app_attempts ))
	do
		info "Starting application (attempt $attempt/$app_attempts)..."
		start_process_group "$app_result_file" monkeydo bin/app.prg "$DEVICE_ID"
		app_pid=$started_pgid
		start_seconds=$SECONDS
		matched=false
		timed_out=false

		while kill -0 "$app_pid" 2>/dev/null
		do
			if [[ -n $LOG_PATTERN ]] && grep -Eq -- "$LOG_PATTERN" "$app_result_file" 2>/dev/null
			then
				matched=true
				info "Log matched pattern [$LOG_PATTERN], stopping application..."
				break
			fi
			if (( SECONDS - start_seconds >= APP_TIMEOUT ))
			then
				timed_out=true
				info "Application attempt $attempt timed out after ${APP_TIMEOUT}s."
				break
			fi
			sleep 0.2
		done

		local_rc=0
		if kill -0 "$app_pid" 2>/dev/null
		then
			stop_process_group "$app_pid"
			local_rc=124
		else
			wait "$app_pid" 2>/dev/null
			local_rc=$?
			#clean up any stray child processes left in the group
			stop_process_group "$app_pid"
		fi

		#the pattern may have been logged just before the application stopped
		if [[ -n $LOG_PATTERN ]] && grep -Eq -- "$LOG_PATTERN" "$app_result_file" 2>/dev/null
		then
			matched=true
		fi

		#in any case, print the result
		info < "$app_result_file"

		if [[ $matched == true ]]
		then
			info "Success! Log matched pattern [$LOG_PATTERN]."
			app_succeeded=true
			break
		fi

		if [[ $local_rc -eq 2 ]] || grep -q "Encountered an app crash." "$app_result_file" 2>/dev/null
		then
			info "Failure! Application crashed."
			break
		fi

		if [[ -z $LOG_PATTERN ]]
		then
			if [[ $timed_out == true ]]
			then
				info "Success! Application ran for [$APP_TIMEOUT]s without crashing."
				app_succeeded=true
				break
			fi
			if [[ $local_rc -ne 0 ]]
			then
				info "Failure! Application exited with code [$local_rc]."
				break
			fi
			info "Success! Application exited normally."
			app_succeeded=true
			break
		fi

		if (( attempt < app_attempts ))
		then
			info "Log pattern was not matched on attempt $attempt; retrying application launch..."
			((attempt++))
			sleep 1
			continue
		fi

		if [[ $timed_out == true ]]
		then
			info "Failure! Log pattern [$LOG_PATTERN] was not matched before timeout."
		elif [[ $local_rc -ne 0 ]]
		then
			info "Failure! Application exited with code [$local_rc]."
		else
			info "Failure! Log pattern [$LOG_PATTERN] was not matched before the application exited."
		fi
		break
	done

	if [[ $app_succeeded == true ]]
	then
		exit 0
	fi
	exit 1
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
