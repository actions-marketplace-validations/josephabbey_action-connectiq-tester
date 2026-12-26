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

### Outputs
* `status`: "success" if tests succeeded, "failure" if not
