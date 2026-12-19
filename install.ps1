# Installs sw8shop for this user, or upgrades it, without administrator rights:
#   irm https://sw8shop.com/install.ps1 | iex
# The programs go to %USERPROFILE%\.local\bin, the data to %USERPROFILE%\.sw8shop. scripts/package.sh puts
# the release key in place of sw8shop ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIDnk5oTNxefvj3kbvXJzz21kudSuGsTN0d8Cp/1zgpm. The installed sw8shop updates itself.
# It is one block, so that an incomplete download runs nothing. It never calls exit, which would close the
# window of `iex`.
& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    $url = 'https://sw8shop.com/updates/stable'
    $bin = Join-Path $env:USERPROFILE '.local\bin'
    $system = Join-Path $env:SystemRoot System32
    $work = Join-Path ([IO.Path]::GetTempPath()) ('sw8shop-' + [guid]::NewGuid())
    New-Item -ItemType Directory $work | Out-Null
    Push-Location $work
    try {
        $keygen = Join-Path $system OpenSSH\ssh-keygen.exe
        if (-not (Test-Path $keygen)) {
            throw 'the signature check needs the OpenSSH Client of Windows: Settings, System, Optional features'
        }
        Set-Content allowed_signers 'sw8shop ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIDnk5oTNxefvj3kbvXJzz21kudSuGsTN0d8Cp/1zgpm' -Encoding Ascii
        # The files are not checked until SHA256SUMS is: the size limit keeps a bad source from filling the
        # disk, and the time limit keeps a stalled one from holding the install forever.
        function Get-File($name) {
            & (Join-Path $system curl.exe) -fsSL --proto =https --max-filesize 500000000 --max-time 900 -o $name "$url/$name"
            if ($LASTEXITCODE) { throw "cannot download $name" }
        }
        function Get-Signed($name) {
            Get-File $name
            $sum = Get-Content SHA256SUMS | Where-Object { ($_ -split '  ', 2)[1] -eq $name } | ForEach-Object { ($_ -split '  ')[0] }
            if ($sum -ne (Get-FileHash $name -Algorithm SHA256).Hash.ToLower()) { throw "$name is not the signed file" }
        }
        Get-File SHA256SUMS
        Get-File SHA256SUMS.sig
        # cmd gives ssh-keygen the bytes of SHA256SUMS as they are. PowerShell would change them.
        cmd /c "$keygen -Y verify -f allowed_signers -I sw8shop -n sw8shop-release -s SHA256SUMS.sig < SHA256SUMS >nul 2>&1"
        if ($LASTEXITCODE) { throw 'the release has no valid signature of the sw8shop release key' }
        Get-Signed release.json
        $version = (Get-Content release.json -Raw | ConvertFrom-Json).version
        "downloading sw8shop $version"
        $file = "sw8shop-$version-windows-x64.tar.gz"
        Get-Signed $file
        New-Item -ItemType Directory -Force $bin | Out-Null
        # Beside its place, so that each file moves there by a rename.
        $new = Join-Path $bin ('.sw8shop-' + [guid]::NewGuid())
        New-Item -ItemType Directory $new | Out-Null
        & (Join-Path $system tar.exe) -xzf $file -C $new
        if ($LASTEXITCODE) { throw "cannot unpack $file" }
    } catch {
        "sw8shop: $($_.Exception.Message)"
        return
    } finally {
        Pop-Location
        Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
    }
    & "$new\sw8shop.exe" install $new
    if ($LASTEXITCODE) { return }

    # The entries of this user: the Start menu, Installed apps and the PATH. packaging/test.ps1 leaves them out.
    $window = Join-Path $bin sw8-app.exe
    $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath('Programs')) sw8shop.lnk))
    $shortcut.TargetPath = $window
    $shortcut.Save()
    $entry = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\sw8shop'
    New-Item -Force $entry | Out-Null
    $uninstall = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$bin\sw8shop-uninstall.ps1`""
    @{ DisplayName = 'sw8shop'; DisplayIcon = $window; UninstallString = $uninstall; NoModify = 1; NoRepair = 1 }.GetEnumerator() |
        ForEach-Object { Set-ItemProperty $entry $_.Key $_.Value }
    $path = [Environment]::GetEnvironmentVariable('Path', 'User')
    if (($path -split ';') -notcontains $bin) {
        [Environment]::SetEnvironmentVariable('Path', ((@($path, $bin) | Where-Object { $_ }) -join ';'), 'User')
        "added $bin to your PATH: open a new terminal to run sw8shop by name"
    }
}
