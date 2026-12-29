# ConnectIQ Tester for GitHub Actions

ConnectIQ Tester is a GitHub Action that can be used to run the test "Run No Evil" of a ConnectIQ application. It relies on the Docker image [ghcr.io/matco/connectiq-tester](https://github.com/matco/connectiq-tester).

The action uses a prebuilt container image published to GHCR (`ghcr.io/josephabbey/action-connectiq-tester:latest`) instead of rebuilding the Dockerfile on every run. The image is built and pushed by [.github/workflows/release.yml](.github/workflows/release.yml).

## Usage

Here is a sample step to test your application in your CI workflows:
```yaml
- name: Test application
  id: run_tests
  uses: josephabbey/action-connectiq-tester@v1
  with:
    device: fenix5
```

### Inputs
* `path`: The path of the application to test. By default, the root of the repository will be used.
* `device`: The id of the device used to run the tests. By default, a Fenix 7 will be used.
* `certificate`: The optional path of a certificate used to compile the application relatively to the path of the application. If not specified, a temporary certificate will be generated automatically.
* `settings`: The optional path of a settings file (`*.set`) to load onto the Garmin simulator relatively to the path of the application.
* `typecheck`: The optional type checking level passed to `monkeyc` (`0`=off, `1`=gradual, `2`=informative, `3`=strict). Defaults to `3`.
* `mode`: The optional execution mode. `test` (default) compiles and runs the unit test suite. `app` compiles and runs the full application instead.
* `timeout`: In `app` mode, the maximum number of seconds to run the application before stopping it. Defaults to `30`.
* `log-pattern`: In `app` mode, an optional extended regular expression (POSIX ERE) to wait for in the application log output. When a log line matches, the application is stopped and the action succeeds. If the pattern is not matched before the timeout (or the app exits), the action fails. Without a pattern, a timeout is considered a success as long as the application did not crash.

### Outputs
* `status`: "success" if tests succeeded, "failure" if not
* `log-file`: The path of the debug log file relative to the workspace (`connectiq-tester.log`). The file contains the same debug messages that are written to the step output and is overwritten on each run.

### Running the full application

In `app` mode the application is compiled without unit tests and run in the simulator until one of these happens:

* A log line matches `log-pattern` (success).
* The application crashes (failure).
* `timeout` seconds elapse (success if no `log-pattern` was given, failure if the pattern was not matched).

The Connect IQ simulator's shell connection can occasionally stall during startup. When settings are loaded, the action retries the settings initialization if it stalls. In `app` mode it also retries the application launch up to three times when the expected log pattern is not produced by an attempt; `timeout` applies to each attempt.

```yaml
- name: Run application until ready
  uses: josephabbey/action-connectiq-tester@v1
  with:
    device: fr945
    mode: app
    timeout: 30
    log-pattern: '^READY$'
```
