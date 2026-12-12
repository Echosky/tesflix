# Tesla Media Queue Manager
# Browse the tower library, see what's already converted, and add titles to the queue.
# Usage: powershell -File add.ps1 [-List] [-Search "term"] [-Add "Title"] [-Movie] [-Show]

param(
    [switch]$List,
    [string]$Search,
    [string]$Add,
    [switch]$Movie,
    [switch]$Show,
    [switch]$Status
)

# settings from tesflix.conf (KEY=value lines)
$CONF = @{}
Get-Content (Join-Path $PSScriptRoot "tesflix.conf") | ForEach-Object {
    if ($_ -match '^\s*([A-Z_]+)=(.*)$') { $CONF[$Matches[1]] = ($Matches[2] -replace '\s+#.*$', '').Trim().Trim("'").Trim('"') }
}
$PCMEDIA = $CONF.PC_MEDIA -replace '^/([a-z])/', '$1:/'
$TOWER = $CONF.TOWER_SSH
$MEDIA = $CONF.MEDIA_ROOT
$JOB   = "$($CONF.OUTBOX)/_job"
$HAVE  = "$PCMEDIA/_state/have.txt"
$PROBE = "$JOB/probe.sh"
$TOOLS = $PSScriptRoot

function Get-AlreadyConverted {
    if (Test-Path $HAVE) {
        $lines = Get-Content $HAVE
        $titles = @{}
        foreach ($l in $lines) {
            if ($l -match '^movies/([^/]+)/') { $titles[$Matches[1]] = $true }
            elseif ($l -match '^tv shows/([^/]+)/') { $titles[$Matches[1]] = $true }
        }
        return $titles
    }
    return @{}
}

function Show-Library {
    param([string]$Filter, [string]$Type)
    $converted = Get-AlreadyConverted
    $output = @()

    if ($Type -ne "show") {
        $movies = ssh -n $TOWER "ls '$MEDIA/movies/'" 2>$null | ForEach-Object { $_.Trim() } | Where-Object { $_ }
        foreach ($m in $movies) {
            if ($Filter -and $m -notmatch [regex]::Escape($Filter)) { continue }
            $status = if ($converted.ContainsKey($m)) { "[DONE]" } else { "      " }
            $output += [PSCustomObject]@{ Status = $status; Type = "movie"; Title = $m }
        }
    }

    if ($Type -ne "movie") {
        $shows = ssh -n $TOWER "ls '$MEDIA/tv shows/'" 2>$null | ForEach-Object { $_.Trim() } | Where-Object { $_ }
        foreach ($s in $shows) {
            if ($Filter -and $s -notmatch [regex]::Escape($Filter)) { continue }
            $status = if ($converted.ContainsKey($s)) { "[DONE]" } else { "      " }
            $output += [PSCustomObject]@{ Status = $status; Type = "show"; Title = $s }
        }
    }

    if ($output.Count -eq 0) {
        Write-Host "No matches found." -ForegroundColor Yellow
        return
    }

    Write-Host ""
    Write-Host "  Tower Media Library" -ForegroundColor Cyan
    Write-Host "  ===================" -ForegroundColor DarkCyan
    Write-Host ""

    $lastType = ""
    foreach ($item in $output) {
        if ($item.Type -ne $lastType) {
            $label = if ($item.Type -eq "movie") { "MOVIES" } else { "TV SHOWS" }
            Write-Host ""
            Write-Host "  $label" -ForegroundColor Magenta
            Write-Host "  $('-' * $label.Length)" -ForegroundColor DarkMagenta
            $lastType = $item.Type
        }
        $color = if ($item.Status -eq "[DONE]") { "DarkGray" } else { "White" }
        $tag = if ($item.Status -eq "[DONE]") { "Green" } else { "White" }
        Write-Host "  " -NoNewline
        Write-Host $item.Status -ForegroundColor $tag -NoNewline
        Write-Host " $($item.Title)" -ForegroundColor $color
    }
    Write-Host ""
    Write-Host "  $($output.Count) titles shown. " -NoNewline -ForegroundColor DarkGray
    $done = ($output | Where-Object { $_.Status -eq "[DONE]" }).Count
    Write-Host "$done already converted." -ForegroundColor DarkGray
    Write-Host ""
}

function Add-ToQueue {
    param([string]$Title)

    # Upload probe.sh to tower if not there
    $probeLocal = Join-Path $TOOLS "probe.sh"
    scp -q $probeLocal "${TOWER}:${PROBE}" 2>$null

    # Figure out if it's a movie or show
    $isMovie = ssh -n $TOWER "[ -d '$MEDIA/movies/$Title' ] && echo yes" 2>$null
    $isShow  = ssh -n $TOWER "[ -d '$MEDIA/tv shows/$Title' ] && echo yes" 2>$null

    if ($isMovie -eq "yes") {
        $rel = "movies/$Title"
    } elseif ($isShow -eq "yes") {
        $rel = "tv shows/$Title"
    } else {
        # Fuzzy search
        Write-Host "  Exact match not found. Searching..." -ForegroundColor Yellow
        $matches = @()
        $matches += ssh -n $TOWER "ls '$MEDIA/movies/' 2>/dev/null" | Where-Object { $_ -match [regex]::Escape($Title) }
        $matches += ssh -n $TOWER "ls '$MEDIA/tv shows/' 2>/dev/null" | Where-Object { $_ -match [regex]::Escape($Title) }
        if ($matches.Count -eq 0) {
            Write-Host "  No titles matching '$Title' found on tower." -ForegroundColor Red
            return
        }
        Write-Host ""
        Write-Host "  Did you mean:" -ForegroundColor Cyan
        for ($i = 0; $i -lt $matches.Count; $i++) {
            Write-Host "    [$($i+1)] $($matches[$i].Trim())" -ForegroundColor White
        }
        Write-Host ""
        $pick = Read-Host "  Pick a number (or Enter to cancel)"
        if (-not $pick -or $pick -lt 1 -or $pick -gt $matches.Count) { return }
        $Title = $matches[$pick - 1].Trim()
        return Add-ToQueue -Title $Title
    }

    Write-Host ""
    Write-Host "  Probing: $Title" -ForegroundColor Cyan
    Write-Host "  Scanning files for codec/duration info..." -ForegroundColor DarkGray

    $lines = ssh -n $TOWER "bash $PROBE '$MEDIA' '$rel'" 2>$null | ForEach-Object { $_.Trim() } | Where-Object { $_ }

    if (-not $lines -or $lines.Count -eq 0) {
        Write-Host "  No media files found in $rel" -ForegroundColor Red
        return
    }

    # Filter out already-converted
    $converted = Get-AlreadyConverted
    $haveLines = if (Test-Path $HAVE) { Get-Content $HAVE } else { @() }
    $newLines = @()
    $skipCount = 0

    foreach ($line in $lines) {
        $parts = $line -split '\|'
        $src = $parts[4]
        $srcRel = $src -replace '^/data/', ''
        # Check by outrel logic: movies -> movies/Title/Title.mp4, tv -> keep structure
        if ($srcRel -match '^movies/') {
            $checkPath = "movies/$Title/$Title.mp4"
        } else {
            $checkPath = ($srcRel -replace '\.[^.]+$', '.mp4') -replace ': ', ' - ' -replace '[:\*\?"<>|]', '-'
        }
        if ($haveLines -contains $checkPath) {
            $skipCount++
        } else {
            $newLines += $line
        }
    }

    if ($newLines.Count -eq 0) {
        Write-Host "  All $($lines.Count) files already converted!" -ForegroundColor Green
        return
    }

    Write-Host ""
    Write-Host "  $($newLines.Count) files to queue" -NoNewline -ForegroundColor White
    if ($skipCount -gt 0) {
        Write-Host " ($skipCount already converted, skipped)" -ForegroundColor DarkGray
    } else {
        Write-Host ""
    }

    # Show summary
    $totalGB = 0
    $totalHrs = 0
    foreach ($line in $newLines) {
        $parts = $line -split '\|'
        $totalGB += [double]$parts[6] / 1073741824
        $totalHrs += [double]$parts[5] / 3600000
    }
    Write-Host "  Source size: $([math]::Round($totalGB, 1)) GB, ~$([math]::Round($totalHrs, 1)) hours of content" -ForegroundColor DarkGray
    Write-Host ""

    $confirm = Read-Host "  Add to queue? (y/n)"
    if ($confirm -ne "y") {
        Write-Host "  Cancelled." -ForegroundColor Yellow
        return
    }

    # Append to queue on tower
    $queueData = $newLines -join "`n"
    $queueData | ssh $TOWER "cat >> $JOB/queue.txt"

    Write-Host ""
    Write-Host "  Queued $($newLines.Count) files from '$Title'" -ForegroundColor Green
    $queueSize = ssh -n $TOWER "wc -l < $JOB/queue.txt" 2>$null
    Write-Host "  Queue now has $($queueSize.Trim()) items total" -ForegroundColor DarkGray
    Write-Host ""
}

function Show-Status {
    Write-Host ""
    Write-Host "  Pipeline Status" -ForegroundColor Cyan
    Write-Host "  ===============" -ForegroundColor DarkCyan

    $queueCount = ssh -n $TOWER "wc -l < $JOB/queue.txt 2>/dev/null || echo 0" | ForEach-Object { $_.Trim() }
    $doneCount  = ssh -n $TOWER "wc -l < $JOB/done.txt 2>/dev/null || echo 0" | ForEach-Object { $_.Trim() }
    $failCount  = ssh -n $TOWER "wc -l < $JOB/failed.txt 2>/dev/null || echo 0" | ForEach-Object { $_.Trim() }
    $haveCount  = if (Test-Path $HAVE) { (Get-Content $HAVE).Count } else { 0 }
    $towerDone  = ssh -n $TOWER "[ -f $JOB/tower.finished ] && echo yes || echo no" | ForEach-Object { $_.Trim() }

    Write-Host ""
    Write-Host "  Queue remaining:  $queueCount" -ForegroundColor $(if ($queueCount -eq "0") { "Green" } else { "Yellow" })
    Write-Host "  Tower converted:  $doneCount" -ForegroundColor Cyan
    Write-Host "  Tower workers:    $(if ($towerDone -eq 'yes') { 'finished' } else { 'running' })" -ForegroundColor $(if ($towerDone -eq 'yes') { "Green" } else { "Yellow" })
    Write-Host "  Failed:           $failCount" -ForegroundColor $(if ($failCount -eq "0") { "Green" } else { "Red" })
    Write-Host "  Total on PC:      $haveCount files" -ForegroundColor Green

    # Last few log lines
    Write-Host ""
    Write-Host "  Recent activity:" -ForegroundColor DarkGray
    if (Test-Path "$PCMEDIA/_state/pc.log") {
        Get-Content "$PCMEDIA/_state/pc.log" -Tail 5 | ForEach-Object {
            Write-Host "    $_" -ForegroundColor DarkGray
        }
    }
    Write-Host ""
}

# Main
if ($Status) {
    Show-Status
} elseif ($Add) {
    Add-ToQueue -Title $Add
} elseif ($List -or $Search) {
    $type = if ($Movie) { "movie" } elseif ($Show) { "show" } else { "" }
    Show-Library -Filter $Search -Type $type
} else {
    Write-Host ""
    Write-Host "  Tesla Media Queue Manager" -ForegroundColor Cyan
    Write-Host "  =========================" -ForegroundColor DarkCyan
    Write-Host ""
    Write-Host "  Usage:" -ForegroundColor White
    Write-Host '    .\add.ps1 -List                      Browse all titles' -ForegroundColor DarkGray
    Write-Host '    .\add.ps1 -Search "batman"            Search for a title' -ForegroundColor DarkGray
    Write-Host '    .\add.ps1 -Search "batman" -Movie     Search movies only' -ForegroundColor DarkGray
    Write-Host '    .\add.ps1 -List -Show                 List all TV shows' -ForegroundColor DarkGray
    Write-Host '    .\add.ps1 -Add "The Dark Knight"      Queue a title for conversion' -ForegroundColor DarkGray
    Write-Host '    .\add.ps1 -Status                     Check pipeline status' -ForegroundColor DarkGray
    Write-Host ""
    Write-Host "  [DONE] = already converted. Others are ready to queue." -ForegroundColor DarkGray
    Write-Host ""
}
