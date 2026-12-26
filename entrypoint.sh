#!/bin/bash

#fail if one of the commands fails
set -e

#retrieve parameters
APP_PATH=$1
DEVICE_ID=$2
CERTIFICATE_PATH=$3
SETTINGS_PATH=$4
TYPECHECK_LEVEL=${5:-3}
MODE=${6:-test}
APP_TIMEOUT=${7:-30}
LOG_PATTERN=$8

#write the debug output to a log file in the workspace so later steps can read it
LOG_FILE_NAME=connectiq-tester.log
WORKSPACE_DIR=${GITHUB_WORKSPACE:-$(pwd)}
LOG_FILE="$WORKSPACE_DIR/$LOG_FILE_NAME"
: > "$LOG_FILE"
chmod 644 "$LOG_FILE" 2>/dev/null || true

function info {
	#retrieve message from the parameter
	if [[ -n $1 ]]
	then
		message="$1"
		echo -e "::debug::$message"
		echo -e "$message" >> "$LOG_FILE"
	#or read the message directly
	else
		while read -r message
		do
			info "$message"
		done
	fi
}

#override the HOME enviroment variable
#when executing a Docker Action, GitHub overrides the HOME variable in the command used to run the Docker (it is set to the home of the runner user)
#the HOME must be restored to the standard home of the root user because ConnectIQ depends on it (the devices files are stored in the home folder of the root user)
export HOME=/root

#entering folder when the app is stored relatively to the GitHub workspace
if [[ -n $1 ]]
then
	info "Entering folder $APP_PATH..."
	cd "$APP_PATH"
	info "Now in folder $(pwd)"
fi

#run tests or the application
info "Running in [$MODE] mode on device [$DEVICE_ID] with certificate [$CERTIFICATE_PATH], settings [$SETTINGS_PATH], typecheck level [$TYPECHECK_LEVEL]..."
tester.sh "$DEVICE_ID" "$CERTIFICATE_PATH" "$SETTINGS_PATH" "$TYPECHECK_LEVEL" "$MODE" "$APP_TIMEOUT" "$LOG_PATTERN" | info
result="${PIPESTATUS[0]}"
info "Run finished with result code $result"

#set output variables
echo "log-file=$LOG_FILE_NAME" >> "$GITHUB_OUTPUT"
if [[ $result -eq 0 ]];
then
	echo "status=success" >> "$GITHUB_OUTPUT"
else
	echo "status=failure" >> "$GITHUB_OUTPUT"
fi

exit "$result"
