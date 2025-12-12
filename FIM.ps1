# File Integrity Monitor (FIM) - Optimized Version with Logging

# Configuration
$TargetFolder = ".\Files"
$BaselineFile = ".\baseline.txt"
$LogFile = ".\fim_log.txt"
$HashAlgorithm = "SHA512"
$MonitoringInterval = 1  # seconds

function Write-Log {
    param (
        [Parameter(Mandatory = $true)]
        [string]$Message,
        
        [Parameter(Mandatory = $false)]
        [ValidateSet("INFO", "WARNING", "ERROR", "NEW", "MODIFIED", "DELETED", "RESTORED")]
        [string]$Level = "INFO",
        
        [Parameter(Mandatory = $false)]
        [System.ConsoleColor]$ConsoleColor = "White"
    )
    
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $logEntry = "[$timestamp] [$Level] $Message"
    
    # Write to console
    Write-Host $logEntry -ForegroundColor $ConsoleColor
    
    # Append to log file
    try {
        $logEntry | Out-File -FilePath $LogFile -Append -Encoding UTF8
    }
    catch {
        Write-Host "Failed to write to log file: $_" -ForegroundColor Red
    }
}

function Get-FileHashValue {
    param (
        [Parameter(Mandatory = $true)]
        [string]$FilePath
    )
    
    try {
        $hash = Get-FileHash -Path $FilePath -Algorithm $HashAlgorithm -ErrorAction Stop
        return $hash
    }
    catch {
        Write-Log -Message "Could not hash file: $FilePath - $_" -Level "WARNING" -ConsoleColor Yellow
        return $null
    }
}

function Remove-ExistingBaseline {
    if (Test-Path -Path $BaselineFile) {
        try {
            Remove-Item -Path $BaselineFile -ErrorAction Stop
            Write-Log -Message "Existing baseline removed." -Level "INFO" -ConsoleColor Cyan
        }
        catch {
            Write-Log -Message "Failed to remove existing baseline: $_" -Level "ERROR" -ConsoleColor Red
            exit 1
        }
    }
}

function New-Baseline {
    Remove-ExistingBaseline
    
    if (-not (Test-Path -Path $TargetFolder)) {
        Write-Log -Message "Target folder '$TargetFolder' does not exist." -Level "ERROR" -ConsoleColor Red
        exit 1
    }
    
    $files = Get-ChildItem -Path $TargetFolder -File -Recurse
    
    if ($files.Count -eq 0) {
        Write-Log -Message "No files found in '$TargetFolder'." -Level "WARNING" -ConsoleColor Yellow
        return
    }
    
    $baseline = [System.Collections.ArrayList]::new()
    
    foreach ($file in $files) {
        $hash = Get-FileHashValue -FilePath $file.FullName
        if ($null -ne $hash) {
            [void]$baseline.Add("$($hash.Path)|$($hash.Hash)")
        }
    }
    
    $baseline | Out-File -FilePath $BaselineFile -Encoding UTF8
    Write-Log -Message "Baseline created with $($baseline.Count) file(s)." -Level "INFO" -ConsoleColor Green
}

function Start-FileMonitoring {
    if (-not (Test-Path -Path $BaselineFile)) {
        Write-Log -Message "Baseline file not found. Please create a baseline first (Option A)." -Level "ERROR" -ConsoleColor Red
        return
    }
    
    $fileHashDictionary = @{}
    
    # Load baseline into dictionary
    Get-Content -Path $BaselineFile | ForEach-Object {
        $parts = $_ -split '\|', 2
        if ($parts.Count -eq 2) {
            $fileHashDictionary[$parts[0]] = $parts[1]
        }
    }
    
    if ($fileHashDictionary.Count -eq 0) {
        Write-Log -Message "Baseline is empty or invalid." -Level "ERROR" -ConsoleColor Red
        return
    }
    
    Write-Log -Message "Monitoring started for $($fileHashDictionary.Count) file(s). Press Ctrl+C to stop." -Level "INFO" -ConsoleColor Cyan
    
    # Track files we've already alerted about
    $alertedNewFiles = @{}
    $alertedDeletedFiles = @{}
    
    try {
        while ($true) {
            $currentFiles = Get-ChildItem -Path $TargetFolder -File -Recurse
            
            foreach ($file in $currentFiles) {
                $hash = Get-FileHashValue -FilePath $file.FullName
                
                if ($null -eq $hash) { continue }
                
                $filePath = $hash.Path
                $fileHash = $hash.Hash
                
                if (-not $fileHashDictionary.ContainsKey($filePath)) {
                    # New file detected
                    if (-not $alertedNewFiles.ContainsKey($filePath)) {
                        Write-Log -Message $filePath -Level "NEW" -ConsoleColor Green
                        $alertedNewFiles[$filePath] = $fileHash
                        $fileHashDictionary[$filePath] = $fileHash
                    }
                    elseif ($alertedNewFiles[$filePath] -ne $fileHash) {
                        Write-Log -Message $filePath -Level "MODIFIED" -ConsoleColor Yellow
                        $alertedNewFiles[$filePath] = $fileHash
                        $fileHashDictionary[$filePath] = $fileHash
                    }
                }
                elseif ($fileHashDictionary[$filePath] -ne $fileHash) {
                    # Existing file modified
                    Write-Log -Message $filePath -Level "MODIFIED" -ConsoleColor Yellow
                    $fileHashDictionary[$filePath] = $fileHash
                }
            }
            
            # Check for deleted files
            foreach ($key in @($fileHashDictionary.Keys)) {
                if (-not (Test-Path -Path $key)) {
                    if (-not $alertedDeletedFiles.ContainsKey($key)) {
                        Write-Log -Message $key -Level "DELETED" -ConsoleColor Red
                        $alertedDeletedFiles[$key] = $true
                    }
                }
                elseif ($alertedDeletedFiles.ContainsKey($key)) {
                    Write-Log -Message $key -Level "RESTORED" -ConsoleColor Cyan
                    $alertedDeletedFiles.Remove($key)
                }
            }
            
            Start-Sleep -Seconds $MonitoringInterval
        }
    }
    catch {
        Write-Log -Message "Monitoring stopped." -Level "INFO" -ConsoleColor Cyan
    }
}

function Show-Menu {
    Clear-Host
    Write-Host "====================================" -ForegroundColor Cyan
    Write-Host "    File Integrity Monitor (FIM)    " -ForegroundColor Cyan
    Write-Host "====================================" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "  [A] Collect new Baseline"
    Write-Host "  [B] Begin monitoring files"
    Write-Host "  [C] View log file"
    Write-Host "  [D] Clear log file"
    Write-Host "  [Q] Quit"
    Write-Host ""
}

function Show-LogFile {
    if (Test-Path -Path $LogFile) {
        Write-Host ""
        Write-Host "=== Log File Contents ===" -ForegroundColor Cyan
        Get-Content -Path $LogFile | ForEach-Object {
            if ($_ -match "\[NEW\]") { Write-Host $_ -ForegroundColor Green }
            elseif ($_ -match "\[MODIFIED\]") { Write-Host $_ -ForegroundColor Yellow }
            elseif ($_ -match "\[DELETED\]") { Write-Host $_ -ForegroundColor Red }
            elseif ($_ -match "\[RESTORED\]") { Write-Host $_ -ForegroundColor Cyan }
            elseif ($_ -match "\[WARNING\]") { Write-Host $_ -ForegroundColor Yellow }
            elseif ($_ -match "\[ERROR\]") { Write-Host $_ -ForegroundColor Red }
            else { Write-Host $_ }
        }
        Write-Host "=========================" -ForegroundColor Cyan
    }
    else {
        Write-Host "Log file does not exist yet." -ForegroundColor Yellow
    }
    Write-Host ""
    Read-Host -Prompt "Press Enter to continue"
}

function Clear-LogFile {
    if (Test-Path -Path $LogFile) {
        try {
            Remove-Item -Path $LogFile -ErrorAction Stop
            Write-Host "Log file cleared." -ForegroundColor Green
        }
        catch {
            Write-Host "Failed to clear log file: $_" -ForegroundColor Red
        }
    }
    else {
        Write-Host "Log file does not exist." -ForegroundColor Yellow
    }
    Start-Sleep -Seconds 1
}

# Main execution loop
$running = $true
while ($running) {
    Show-Menu
    $response = Read-Host -Prompt "Select an option"
    
    switch ($response.ToUpper()) {
        "A" { 
            New-Baseline
            Read-Host -Prompt "Press Enter to continue"
        }
        "B" { Start-FileMonitoring }
        "C" { Show-LogFile }
        "D" { Clear-LogFile }
        "Q" { 
            Write-Host "Goodbye!" -ForegroundColor Cyan
            $running = $false
        }
        default { 
            Write-Host "Invalid option." -ForegroundColor Red
            Start-Sleep -Seconds 1
        }
    }
}
