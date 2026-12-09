/* GUI-subsystem launcher: starts a console program with no console of its own
   and with stdio redirected to NUL - the same situation mintty puts a child in. */
#include <windows.h>
#include <stdio.h>
int WINAPI wWinMain (HINSTANCE a, HINSTANCE b, LPWSTR cmdline, int show)
{
  HANDLE nul = CreateFileW (L"NUL", GENERIC_READ|GENERIC_WRITE,
                            FILE_SHARE_READ|FILE_SHARE_WRITE, NULL,
                            OPEN_EXISTING, 0, NULL);
  if (nul == INVALID_HANDLE_VALUE) return 2;
  SetHandleInformation (nul, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT);
  STARTUPINFOW si = {0};
  si.cb = sizeof si;
  si.dwFlags = STARTF_USESTDHANDLES;
  si.hStdInput = si.hStdOutput = si.hStdError = nul;
  PROCESS_INFORMATION pi;
  if (!CreateProcessW (NULL, cmdline, NULL, NULL, TRUE,
                        DETACHED_PROCESS | CREATE_NEW_PROCESS_GROUP, NULL, NULL, &si, &pi))
    { CloseHandle (nul); return 3; }
  WaitForSingleObject (pi.hProcess, INFINITE);
  DWORD rc = 0;
  GetExitCodeProcess (pi.hProcess, &rc);
  CloseHandle (pi.hThread); CloseHandle (pi.hProcess); CloseHandle (nul);
  return (int) rc;
}
