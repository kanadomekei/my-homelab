[CmdletBinding(SupportsShouldProcess)]
param(
    [ValidateSet("Ensure", "Start", "Stop", "Status", "EjectIso")]
    [string]$Action = "Status",

    [string]$VMName = "talos-hyperv-a6",
    [string]$SwitchName = "Talos-LAN",
    [string]$PhysicalAdapterDescription = "Realtek Gaming 2.5GbE Family Controller",
    [string]$StaticMacAddress = "00155D0B0500",
    [int]$ProcessorCount = 12,
    [UInt64]$MemoryStartupBytes = 16GB,
    [UInt64]$VhdSizeBytes = 100GB,
    [int]$AutomaticStartDelaySeconds = 60,
    [string]$VhdPath = "C:\ProgramData\Microsoft\Windows\Virtual Hard Disks\talos-hyperv-a6.vhdx",
    [string]$IsoPath = "C:\ProgramData\Talos\metal-amd64-v1.12.6.iso",
    [string]$IsoUrl = "https://github.com/siderolabs/talos/releases/download/v1.12.6/metal-amd64.iso",
    [string]$IsoSha256 = "6b5c0e4d02c916789422b1b75d54f151302f30f892f0c183d375859189101351",
    [switch]$StartAfterEnsure,
    [switch]$AttachInstallerIso,
    [switch]$ExposeVirtualizationExtensions
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

function Assert-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw "Run this script from an elevated PowerShell session."
    }
}

function Get-TalosVMStatus {
    $vm = Get-VM -Name $VMName -ErrorAction SilentlyContinue
    if (-not $vm) {
        [pscustomobject]@{
            Name = $VMName
            State = "Absent"
        }
        return
    }

    $adapter = Get-VMNetworkAdapter -VMName $VMName
    $dvd = Get-VMDvdDrive -VMName $VMName
    $disk = Get-VMHardDiskDrive -VMName $VMName | Select-Object -First 1
    $processor = Get-VMProcessor -VMName $VMName

    [pscustomobject]@{
        Name = $vm.Name
        State = $vm.State
        Generation = $vm.Generation
        ProcessorCount = $vm.ProcessorCount
        MemoryGiB = [math]::Round($vm.MemoryStartup / 1GB, 2)
        VhdPath = $disk.Path
        VhdMaximumGiB = if (Test-Path $disk.Path) {
            [math]::Round((Get-VHD -Path $disk.Path).Size / 1GB, 2)
        } else {
            $null
        }
        SwitchName = $adapter.SwitchName
        MacAddress = $adapter.MacAddress
        DynamicMac = $adapter.DynamicMacAddressEnabled
        CheckpointType = $vm.CheckpointType
        AutomaticCheckpoints = $vm.AutomaticCheckpointsEnabled
        SecureBoot = (Get-VMFirmware -VMName $VMName).SecureBoot
        IsoPath = $dvd.Path
        AutomaticStartAction = $vm.AutomaticStartAction
        AutomaticStartDelay = $vm.AutomaticStartDelay
        AutomaticStopAction = $vm.AutomaticStopAction
        NestedVirtualization = $processor.ExposeVirtualizationExtensions
    }
}

function Ensure-ExternalSwitch {
    $switch = Get-VMSwitch -Name $SwitchName -ErrorAction SilentlyContinue
    if ($switch) {
        if ($switch.SwitchType -ne "External") {
            throw "The existing switch '$SwitchName' is not an external switch."
        }
        return $switch
    }

    $adapter = Get-NetAdapter -Physical |
        Where-Object { $_.InterfaceDescription -eq $PhysicalAdapterDescription } |
        Select-Object -First 1
    if (-not $adapter) {
        throw "Physical adapter '$PhysicalAdapterDescription' was not found."
    }

    Write-Warning "Creating an external switch can briefly interrupt the Windows LAN connection."
    New-VMSwitch -Name $SwitchName -NetAdapterName $adapter.Name -AllowManagementOS $true
}

function Ensure-TalosIso {
    $directory = Split-Path -Parent $IsoPath
    New-Item -ItemType Directory -Path $directory -Force | Out-Null

    if (-not (Test-Path $IsoPath)) {
        Write-Host "Downloading Talos ISO from $IsoUrl"
        if (Get-Command Start-BitsTransfer -ErrorAction SilentlyContinue) {
            Start-BitsTransfer -Source $IsoUrl -Destination $IsoPath
        } else {
            Invoke-WebRequest -Uri $IsoUrl -OutFile $IsoPath
        }
    }

    $actualSha256 = (Get-FileHash -Path $IsoPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actualSha256 -ne $IsoSha256.ToLowerInvariant()) {
        throw "Talos ISO SHA-256 mismatch: $actualSha256"
    }
}

function Ensure-TalosVM {
    Assert-Administrator

    $feature = Get-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All
    if ($feature.State -ne "Enabled") {
        throw "Microsoft-Hyper-V-All is not enabled."
    }

    Ensure-ExternalSwitch | Out-Null

    $vm = Get-VM -Name $VMName -ErrorAction SilentlyContinue
    if ($vm -and $vm.State -ne "Off") {
        throw "VM '$VMName' must be Off before running Ensure. Drain and stop it first."
    }

    $created = -not $vm
    if ($created) {
        Ensure-TalosIso
        $vhdDirectory = Split-Path -Parent $VhdPath
        New-Item -ItemType Directory -Path $vhdDirectory -Force | Out-Null
        if (Test-Path $VhdPath) {
            throw "VHDX already exists at '$VhdPath', but VM '$VMName' is absent. Move it or attach it manually."
        }

        $vm = New-VM `
            -Name $VMName `
            -Generation 2 `
            -MemoryStartupBytes $MemoryStartupBytes `
            -NewVHDPath $VhdPath `
            -NewVHDSizeBytes $VhdSizeBytes `
            -SwitchName $SwitchName
        Add-VMDvdDrive -VMName $VMName -Path $IsoPath | Out-Null
    }

    if ($vm.Generation -ne 2) {
        throw "VM '$VMName' must be a Generation 2 VM."
    }

    Set-VMProcessor `
        -VMName $VMName `
        -Count $ProcessorCount `
        -ExposeVirtualizationExtensions ([bool]$ExposeVirtualizationExtensions)
    Set-VMMemory -VMName $VMName -DynamicMemoryEnabled $false -StartupBytes $MemoryStartupBytes
    Set-VM `
        -Name $VMName `
        -AutomaticStartAction StartIfRunning `
        -AutomaticStartDelay $AutomaticStartDelaySeconds `
        -AutomaticStopAction ShutDown `
        -AutomaticCheckpointsEnabled $false `
        -CheckpointType Disabled

    $networkAdapter = Get-VMNetworkAdapter -VMName $VMName
    if ($networkAdapter.SwitchName -ne $SwitchName) {
        Connect-VMNetworkAdapter -VMName $VMName -SwitchName $SwitchName
    }
    Set-VMNetworkAdapter -VMName $VMName -StaticMacAddress $StaticMacAddress

    $dvd = Get-VMDvdDrive -VMName $VMName
    if ($created -or $AttachInstallerIso) {
        Ensure-TalosIso
        if (-not $dvd) {
            Add-VMDvdDrive -VMName $VMName -Path $IsoPath | Out-Null
            $dvd = Get-VMDvdDrive -VMName $VMName
        } elseif (-not $dvd.Path) {
            Set-VMDvdDrive `
                -VMName $VMName `
                -ControllerNumber $dvd.ControllerNumber `
                -ControllerLocation $dvd.ControllerLocation `
                -Path $IsoPath
            $dvd = Get-VMDvdDrive -VMName $VMName
        }
        Set-VMFirmware -VMName $VMName -EnableSecureBoot Off -FirstBootDevice $dvd
    } else {
        Set-VMFirmware -VMName $VMName -EnableSecureBoot Off
    }

    if ($StartAfterEnsure) {
        Start-VM -Name $VMName | Out-Null
    }

    Get-TalosVMStatus
}

Assert-Administrator

switch ($Action) {
    "Ensure" {
        if ($PSCmdlet.ShouldProcess($VMName, "Ensure Talos Hyper-V worker configuration")) {
            Ensure-TalosVM
        }
    }
    "Start" {
        if ($PSCmdlet.ShouldProcess($VMName, "Start VM")) {
            Start-VM -Name $VMName
            Get-TalosVMStatus
        }
    }
    "Stop" {
        Write-Warning "Drain the Kubernetes node before stopping this VM."
        if ($PSCmdlet.ShouldProcess($VMName, "Stop VM")) {
            Stop-VM -Name $VMName
            Get-TalosVMStatus
        }
    }
    "EjectIso" {
        if ($PSCmdlet.ShouldProcess($VMName, "Eject Talos installer ISO")) {
            $dvd = Get-VMDvdDrive -VMName $VMName
            if ($dvd.Path) {
                Set-VMDvdDrive `
                    -VMName $VMName `
                    -ControllerNumber $dvd.ControllerNumber `
                    -ControllerLocation $dvd.ControllerLocation `
                    -Path $null
            }
            Get-TalosVMStatus
        }
    }
    "Status" {
        Get-TalosVMStatus
    }
}
