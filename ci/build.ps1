# Run only from the dedicated runner checkout.
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$root = $env:XUELING_ROOT
Set-Location (Split-Path $PSScriptRoot)
if (!(Test-Path $env:XUELING_ENV)) { throw 'Set XUELING_ENV to the local Compose environment file' }
$config = Get-Content $env:XUELING_ENV -Raw | ConvertFrom-StringData
$defines = @(
    "--dart-define=LISTING_API_URL=http://$($config.OIDC_HOST):$($config.API_PORT)/api/v1"
    "--dart-define=OIDC_ISSUER=http://$($config.OIDC_HOST):$($config.OIDC_PORT)/realms/xueling"
)
# Use the same Python dependencies as the listing service, without production data.
docker build --quiet -f listing-service/Dockerfile -t xueling-ci-tests:local .
docker run --rm --network none --mount "type=bind,source=$PWD,target=/src,readonly" -e PYTHONPATH=/src -w /src xueling-ci-tests:local sh -ec 'python -m unittest discover -s tests -p "test_*.py" && cd listing-service && python -m unittest'

Set-Location mobile-service
$env:PUB_CACHE = "$root\pub"
$env:JAVA_HOME = "$root\jdk"
$env:ANDROID_HOME = "$root\android"
$env:GRADLE_OPTS = '-Dorg.gradle.workers.max=2 -Dorg.gradle.jvmargs=-Xmx2048m -Dorg.gradle.project.android.overridePathCheck=true'
$flutter = "$root\flutter\bin\flutter.bat"
& $flutter pub get --enforce-lockfile
& $flutter analyze --no-pub
& $flutter test --no-pub --reporter expanded @defines
& $flutter build apk --debug --no-pub @defines
Get-FileHash build/app/outputs/flutter-apk/app-debug.apk
