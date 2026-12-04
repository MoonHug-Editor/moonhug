$ErrorActionPreference = 'Stop'

$out = $null
for ($i = 0; $i + 1 -lt $args.Count; $i++) {
    if ($args[$i] -eq '-o') {
        $out = $args[$i + 1]
        break
    }
}

if (-not $out) {
    [Console]::Error.WriteLine("Missing -o argument")
    exit 2
}

$lines = [System.Collections.Generic.List[string]]::new()

function Add-Box {
    param(
        [string]$Name,
        [string]$X0, [string]$X1,
        [string]$Y0, [string]$Y1
    )

    $lines.Add("o convex_$Name")

    foreach ($x in @($X0, $X1)) {
        foreach ($y in @($Y0, $Y1)) {
            foreach ($z in @("-0.5", "0.5")) {
                $lines.Add("v $x $y $z")
            }
        }
    }
}

Add-Box "0" "-1.5" "1.5" "-1.5" "-0.5"
Add-Box "1" "-1.5" "-0.5" "-0.5" "1.5"
Add-Box "2" "0.5" "1.5" "-0.5" "1.5"

[System.IO.File]::WriteAllLines(
    $out,
    $lines.ToArray(),
    [System.Text.Encoding]::ASCII
)

Write-Output "[CoACD] [info] iter 0 ---- waiting pool: 1"