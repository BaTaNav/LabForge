@{
    name     = 'poc-lab'
    machines = @(
        @{ name = 'alpine'; image = 'alpine-base.vhdx'; cpu = 1; memoryMB = 512; ports = @(22) }
    )
}