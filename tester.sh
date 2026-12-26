#!/bin/bash

#retrieve parameters
DEVICE_ID=${1:-fenix7}
CERTIFICATE_PATH=$2
SETTINGS_PATH=$3
TYPECHECK_LEVEL=${4:-3}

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

#generate temporary certificate if required
if [[ -z $CERTIFICATE_PATH ]]
then
	info "Generating temporary certificate..."
	openssl genrsa -out /tmp/key.pem 4096 && openssl pkcs8 -topk8 -inform PEM -outform DER -in /tmp/key.pem -out /tmp/key.der -nocrypt
	CERTIFICATE_PATH=/tmp/key.der
fi

#compile application
info "Compiling application with typecheck level [$TYPECHECK_LEVEL]..."

if ! monkeyc -f monkey.jungle -d "$DEVICE_ID" -o bin/app.prg -y "$CERTIFICATE_PATH" -t -l "$TYPECHECK_LEVEL"; then
	info "Compilation failed!"
	exit 1
fi

#check if the compiler produced a resulting program file
if [[ ! -f bin/app.prg ]]; then
	info "Compilation failed!"
	exit 1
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
