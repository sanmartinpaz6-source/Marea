/* Marea.exe: deja el programa en %LOCALAPPDATA%\Marea\app y lo abre. */
#define UNICODE
#define _UNICODE
#include <windows.h>
#include <wchar.h>
#include <shellapi.h>
#include <string.h>
#include "datos.h"

static int guardar(const wchar_t *ruta, const void *datos, DWORD n) {
    HANDLE f = CreateFileW(ruta, GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    DWORD escrito = 0;
    if (f == INVALID_HANDLE_VALUE) return 0;
    BOOL ok = WriteFile(f, datos, n, &escrito, NULL);
    CloseHandle(f);
    return ok && escrito == n;
}

static int esAdmin(void) {
    SID_IDENTIFIER_AUTHORITY nt = SECURITY_NT_AUTHORITY;
    PSID grupo = NULL;
    BOOL si = FALSE;
    if (AllocateAndInitializeSid(&nt, 2, SECURITY_BUILTIN_DOMAIN_RID, DOMAIN_ALIAS_RID_ADMINS, 0, 0, 0, 0, 0, 0, &grupo)) {
        CheckTokenMembership(NULL, grupo, &si);
        FreeSid(grupo);
    }
    return si;
}

/* Deja el archivo sin permiso de escritura para otros y comprueba que sea el nuestro. */
static HANDLE bloquear(const wchar_t *ruta, const unsigned char *datos, DWORD n) {
    HANDLE f = CreateFileW(ruta, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    DWORD leido = 0;
    if (f == INVALID_HANDLE_VALUE) return f;
    unsigned char *copia = HeapAlloc(GetProcessHeap(), 0, n);
    if (GetFileSize(f, NULL) != n || !copia || !ReadFile(f, copia, n, &leido, NULL) || leido != n || memcmp(copia, datos, n) != 0) {
        CloseHandle(f);
        f = INVALID_HANDLE_VALUE;
    }
    if (copia) HeapFree(GetProcessHeap(), 0, copia);
    return f;
}

static int fallo(const wchar_t *texto) {
    MessageBoxW(NULL, texto, L"Marea", MB_ICONERROR);
    return 1;
}

int WINAPI wWinMain(HINSTANCE h, HINSTANCE p, PWSTR args, int show) {
    wchar_t base[MAX_PATH], dir[MAX_PATH * 2], ruta[MAX_PATH * 2], ps[MAX_PATH * 2], exe[MAX_PATH * 2], cmd[4096];
    char exe8[MAX_PATH * 6] = "\xEF\xBB\xBF";
    if (!esAdmin()) {
        GetModuleFileNameW(NULL, exe, MAX_PATH * 2);
        ShellExecuteW(NULL, L"runas", exe, NULL, NULL, SW_SHOWNORMAL);
        return 0;
    }
    DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", base, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) return fallo(L"No se encontro la carpeta del usuario.");
    swprintf(dir, MAX_PATH * 2, L"%ls\\Marea", base);
    CreateDirectoryW(dir, NULL);
    wcscat(dir, L"\\app");
    CreateDirectoryW(dir, NULL);

    swprintf(ruta, MAX_PATH * 2, L"%ls\\Marea.ps1", dir);
    guardar(ruta, programa, sizeof programa);
    HANDLE candado = bloquear(ruta, programa, sizeof programa);
    if (candado == INVALID_HANDLE_VALUE) return fallo(L"No se pudo preparar el programa. Cierre Marea y vuelva a abrirla.");
    swprintf(ruta, MAX_PATH * 2, L"%ls\\marea.ico", dir);
    guardar(ruta, icono, sizeof icono);
    GetModuleFileNameW(NULL, exe, MAX_PATH * 2);
    WideCharToMultiByte(CP_UTF8, 0, exe, -1, exe8 + 3, sizeof exe8 - 3, NULL, NULL);
    swprintf(ruta, MAX_PATH * 2, L"%ls\\exe.txt", dir);
    guardar(ruta, exe8, (DWORD)strlen(exe8));

    GetSystemDirectoryW(base, MAX_PATH);
    swprintf(ps, MAX_PATH * 2, L"%ls\\WindowsPowerShell\\v1.0\\powershell.exe", base);
    swprintf(cmd, 4096, L"\"%ls\" -NoProfile -STA -ExecutionPolicy Bypass -File \"%ls\\Marea.ps1\"", ps, dir);
    STARTUPINFOW si = { sizeof si };
    /* Los errores del programa quedan en %LOCALAPPDATA%\Marea\errores.log */
    wchar_t log[MAX_PATH * 2], previo[MAX_PATH * 2];
    swprintf(log, MAX_PATH * 2, L"%ls\\..\\errores.log", dir);
    swprintf(previo, MAX_PATH * 2, L"%ls\\..\\errores_anterior.log", dir);
    MoveFileExW(log, previo, MOVEFILE_REPLACE_EXISTING);
    SECURITY_ATTRIBUTES sa = { sizeof sa, NULL, TRUE };
    HANDLE registro = CreateFileW(log, GENERIC_WRITE, FILE_SHARE_READ, &sa, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (registro != INVALID_HANDLE_VALUE) {
        si.dwFlags = STARTF_USESTDHANDLES;
        si.hStdOutput = registro;
        si.hStdError = registro;
    }
    PROCESS_INFORMATION pi;
    if (!CreateProcessW(ps, cmd, NULL, NULL, registro != INVALID_HANDLE_VALUE, CREATE_NO_WINDOW, NULL, dir, &si, &pi))
        return fallo(L"No se pudo abrir Windows PowerShell.");
    CloseHandle(pi.hThread);
    WaitForSingleObject(pi.hProcess, INFINITE);
    CloseHandle(pi.hProcess);
    CloseHandle(candado);
    return 0;
}
