$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Set-Location (Split-Path $PSScriptRoot)
$sha = git rev-parse HEAD
if ($env:GITHUB_REF -ne 'refs/heads/master' -or $sha -ne $env:GITHUB_SHA) { throw 'Only master can deploy' }
$env:GITEA_HEADER = 'Authorization: Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("x-access-token:$env:CI_TOKEN"))
$tip = git -c credential.helper= -c http.proxy= --config-env=http.extraHeader=GITEA_HEADER ls-remote --exit-code http://127.0.0.1:3000/danil/xueling.git refs/heads/master
Remove-Item Env:GITEA_HEADER, Env:CI_TOKEN
if (($tip -split '\s+')[0] -ne $sha) { Write-Host 'Newer master queued, skipping deploy'; return }

$state = "$env:LOCALAPPDATA\XuelingCI"
$marker = "$state\deployed.sha"
$previous = if (Test-Path $marker) { (Get-Content $marker -Raw).Trim() }
$changes = if ($previous) { git diff --name-only $previous $sha } else { 'compose.yaml' }
$all = $changes -match '^(compose(\.lan)?\.yaml$|shared/|ci/deploy\.ps1$)'
$auth = $all -or ($changes -match '^auth-service/')
$profile = $all -or ($changes -match '^profile-service/')
$listings = $all -or ($changes -match '^listing-service/')
$proxy = $all -or ($changes -match '^infra/.*\.conf$')
$build = @()
$update = @()
if ($auth) { $build += 'auth-service'; $update += 'auth-service','auth-worker' }
if ($profile) { $build += 'profile-service'; $update += 'profile-service','profile-worker' }
if ($listings) { $build += 'app-service'; $update += 'app-service' }

# Use stable bind mounts outside the runner checkout. Preserve the existing Compose project and volumes.
$live = "$state\live"
$downloads = "$live\mobile-service\build\app\outputs\flutter-apk"
New-Item -ItemType Directory -Path $downloads -Force | Out-Null
if ($build.Count -or $proxy) {
    # Remove only files deleted from the previous deployed revision.
    if ($previous) {
        $removed = git diff --no-renames --diff-filter=D --name-only $previous $sha -- infra auth-service profile-service listing-service shared
        foreach ($file in $removed) {
            $target = [IO.Path]::GetFullPath((Join-Path $live $file))
            if (!$target.StartsWith("$live\", [StringComparison]::OrdinalIgnoreCase)) { throw 'Invalid path' }
            if (Test-Path -LiteralPath $target -PathType Leaf) { Remove-Item -LiteralPath $target }
        }
    }
    git archive -o "$state\backend.tar" HEAD compose.yaml compose.lan.yaml infra auth-service profile-service listing-service shared
    tar.exe -xf "$state\backend.tar" -C $live
    Push-Location $live
    try {
        $compose = @('compose','--env-file',$env:XUELING_ENV,'-p','xueling','-f','compose.yaml','-f','compose.lan.yaml')
        docker @compose config --quiet
        if ($build.Count) { docker @compose --parallel 1 build @build }
        if ($auth) { docker @compose run --rm --no-deps auth-migrate }
        if ($update.Count) { docker @compose up -d --no-deps --no-build --wait --wait-timeout 180 @update }
        if ($proxy) { docker @compose up -d --no-deps --force-recreate --wait nginx }
        docker @compose exec -T nginx nginx -t
        docker @compose exec -T nginx nginx -s reload
    } finally { Pop-Location }
} else { Write-Host 'No backend changes' }
$config = Get-Content $env:XUELING_ENV -Raw | ConvertFrom-StringData
Invoke-RestMethod "http://127.0.0.1:$($config.API_PORT)/api/v1/auth/config" -MaximumRetryCount 4 -RetryIntervalSec 3 | Out-Null
Copy-Item mobile-service/build/app/outputs/flutter-apk/app-debug.apk "$downloads\pending.apk" -Force
[IO.File]::Move("$downloads\pending.apk","$downloads\app-debug.apk",$true)
Set-Content $marker $sha -Encoding ascii
Write-Host "Deployed $sha"
