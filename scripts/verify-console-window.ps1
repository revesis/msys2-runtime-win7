# Starts a console program from a windowless (GUI subsystem) parent - which is
# what mintty/Explorer do - and reports any *visible* console window that shows
# up meanwhile.  With cygwin-console-helper.exe installed there must be none.
#
#   powershell -ExecutionPolicy Bypass -File verify-console-window.ps1
#   powershell -ExecutionPolicy Bypass -File verify-console-window.ps1 `
#              -Bash 'C:\msys64\usr\bin\bash.exe'
param(
    [string]$Bash  = 'C:\msys64\usr\bin\bash.exe',
    [string]$CmdArg = '',
    [int]$WaitMs = 2500
)
if (-not $CmdArg) { $CmdArg = ('"{0}" -lc "sleep 4"' -f $Bash) }
$guiRun = Join-Path $PSScriptRoot 'gui-run.exe'
if (-not (Test-Path $guiRun)) {
    Write-Output "gui-run.exe missing - build it with: x86_64-w64-mingw32-gcc -O2 -static -s -mwindows -municode -o gui-run.exe gui-run.c"
    exit 2
}
Add-Type -Namespace W -Name U -MemberDefinition @'
public delegate bool EnumProc(IntPtr h, IntPtr l);
[DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc f, IntPtr l);
[DllImport("user32.dll")] public static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
[DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, System.Text.StringBuilder s, int n);
'@

function Get-Consoles {
    $o = New-Object System.Collections.ArrayList
    $cb = [W.U+EnumProc]{
        param($h, $l)
        $p = 0
        [void][W.U]::GetWindowThreadProcessId($h, [ref]$p)
        $c = New-Object System.Text.StringBuilder 64
        [void][W.U]::GetClassName($h, $c, 64)
        if ($c.ToString() -eq 'ConsoleWindowClass') {
            $t = New-Object System.Text.StringBuilder 260
            [void][W.U]::GetWindowTextW($h, $t, 260)
            [void]$o.Add([pscustomobject]@{ Hwnd = [int64]$h; Pid = $p; Visible = [W.U]::IsWindowVisible($h); Title = $t.ToString() })
        }
        $true
    }
    [void][W.U]::EnumWindows($cb, [IntPtr]::Zero)
    return $o
}

$before = Get-Consoles
$p = Start-Process -FilePath $guiRun -ArgumentList $CmdArg -PassThru
Start-Sleep -Milliseconds $WaitMs
$after = Get-Consoles
$new = @($after | Where-Object { @($before.Hwnd) -notcontains $_.Hwnd })
Write-Output ("new console windows: {0}" -f $new.Count)
foreach ($w in $new) {
    Write-Output ("   pid={0} visible={1} title='{2}'" -f $w.Pid, $w.Visible, $w.Title)
}
$vis = @($new | Where-Object Visible).Count
Write-Output ("visible among them: {0}" -f $vis)
$null = $p.WaitForExit(15000)
if ($vis -eq 0) { Write-Output "RESULT: no visible console window" } else { Write-Output "RESULT: VISIBLE console window appeared" }
