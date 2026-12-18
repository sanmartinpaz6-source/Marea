/* Instalar Marea.exe: instala, crea accesos directos y se registra en "Aplicaciones instaladas".
   Con /desinstalar quita todo lo que instalo. */
#define COBJMACROS
#include <windows.h>
#include <commctrl.h>
#include <shlobj.h>
#include <shellapi.h>
#include <wchar.h>
#include "carga.h"

#define CLAVE L"Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Marea"
#define NOMBRE L"Marea - Optimizador de PC"
#define VERSION_APP L"1.0.0"
#define LARGO 1024

static HINSTANCE inst;

static int dialogo(const wchar_t *titulo, const wchar_t *texto, const wchar_t *casilla, BOOL *marcada,
                   const wchar_t *boton1, const wchar_t *boton2, int icono_error) {
    TASKDIALOG_BUTTON b[2] = { { 100, boton1 }, { 101, boton2 } };
    TASKDIALOGCONFIG c = { sizeof c };
    int elegido = 0;
    c.hInstance = inst;
    c.dwFlags = TDF_USE_HICON_MAIN | TDF_ALLOW_DIALOG_CANCELLATION | TDF_POSITION_RELATIVE_TO_WINDOW;
    c.hMainIcon = icono_error ? LoadIconW(NULL, IDI_ERROR) : LoadIconW(inst, MAKEINTRESOURCEW(1));
    c.pszWindowTitle = L"Marea";
    c.pszMainInstruction = titulo;
    c.pszContent = texto;
    c.pButtons = b;
    c.cButtons = boton2 ? 2 : 1;
    c.nDefaultButton = 100;
    c.pszVerificationText = casilla;
    if (casilla && marcada && *marcada) c.dwFlags |= TDF_VERIFICATION_FLAG_CHECKED;
    if (FAILED(TaskDialogIndirect(&c, &elegido, NULL, marcada))) {
        return MessageBoxW(NULL, texto, titulo, (boton2 ? MB_OKCANCEL : MB_OK) | MB_ICONINFORMATION) == IDOK;
    }
    return elegido == 100;
}

static void carpeta(int csidl, wchar_t *sal) { sal[0] = 0; SHGetFolderPathW(NULL, csidl, NULL, 0, sal); }

static int esAdmin(void) {
    SID_IDENTIFIER_AUTHORITY nt = SECURITY_NT_AUTHORITY;
    PSID g = NULL; BOOL si = FALSE;
    if (AllocateAndInitializeSid(&nt, 2, SECURITY_BUILTIN_DOMAIN_RID, DOMAIN_ALIAS_RID_ADMINS, 0, 0, 0, 0, 0, 0, &g)) {
        CheckTokenMembership(NULL, g, &si); FreeSid(g);
    }
    return si;
}

static int acceso(const wchar_t *lnk, const wchar_t *destino, const wchar_t *dir) {
    IShellLinkW *sl = NULL; IPersistFile *pf = NULL; int ok = 0;
    if (FAILED(CoCreateInstance(&CLSID_ShellLink, NULL, CLSCTX_INPROC_SERVER, &IID_IShellLinkW, (void **)&sl))) return 0;
    IShellLinkW_SetPath(sl, destino);
    IShellLinkW_SetWorkingDirectory(sl, dir);
    IShellLinkW_SetDescription(sl, NOMBRE);
    IShellLinkW_SetIconLocation(sl, destino, 0);
    if (SUCCEEDED(IShellLinkW_QueryInterface(sl, &IID_IPersistFile, (void **)&pf))) {
        ok = SUCCEEDED(IPersistFile_Save(pf, lnk, TRUE));
        IPersistFile_Release(pf);
    }
    IShellLinkW_Release(sl);
    return ok;
}

static void borrarCarpeta(const wchar_t *ruta) {
    wchar_t doble[LARGO + 2] = { 0 };
    SHFILEOPSTRUCTW op = { 0 };
    if (!ruta[0] || GetFileAttributesW(ruta) == INVALID_FILE_ATTRIBUTES) return;
    wcsncpy(doble, ruta, LARGO);
    op.wFunc = FO_DELETE;
    op.pFrom = doble;
    op.fFlags = FOF_NO_UI;
    SHFileOperationW(&op);
}

static void ejecutarOculto(wchar_t *cmd) {
    STARTUPINFOW si = { sizeof si }; PROCESS_INFORMATION pi;
    if (CreateProcessW(NULL, cmd, NULL, NULL, FALSE, CREATE_NO_WINDOW, NULL, NULL, &si, &pi)) {
        WaitForSingleObject(pi.hProcess, 15000);
        CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
    }
}

/* Marea abierta = Marea.exe en uso o su copia del programa bloqueada. */
static int mareaAbierta(const wchar_t *exe) {
    wchar_t app[LARGO], ps[LARGO];
    HANDLE f;
    if (GetFileAttributesW(exe) != INVALID_FILE_ATTRIBUTES) {
        f = CreateFileW(exe, GENERIC_WRITE, 0, NULL, OPEN_EXISTING, 0, NULL);
        if (f == INVALID_HANDLE_VALUE) return 1;
        CloseHandle(f);
    }
    if (GetEnvironmentVariableW(L"LOCALAPPDATA", app, LARGO)) {
        swprintf(ps, LARGO, L"%ls\\Marea\\app\\Marea.ps1", app);
        if (GetFileAttributesW(ps) != INVALID_FILE_ATTRIBUTES) {
            f = CreateFileW(ps, GENERIC_WRITE, 0, NULL, OPEN_EXISTING, 0, NULL);
            if (f == INVALID_HANDLE_VALUE) return 1;
            CloseHandle(f);
        }
    }
    return 0;
}

static void rutas(wchar_t *dir, wchar_t *exe, wchar_t *desins, wchar_t *lnkInicio, wchar_t *lnkEscritorio) {
    wchar_t base[LARGO];
    GetEnvironmentVariableW(L"LOCALAPPDATA", base, LARGO);
    swprintf(dir, LARGO, L"%ls\\Programs\\Marea", base);
    swprintf(exe, LARGO, L"%ls\\Marea.exe", dir);
    swprintf(desins, LARGO, L"%ls\\Desinstalar Marea.exe", dir);
    carpeta(CSIDL_PROGRAMS, base);
    swprintf(lnkInicio, LARGO, L"%ls\\Marea.lnk", base);
    carpeta(CSIDL_DESKTOPDIRECTORY, base);
    swprintf(lnkEscritorio, LARGO, L"%ls\\Marea.lnk", base);
}

static int instalar(void) {
    wchar_t dir[LARGO], exe[LARGO], desins[LARGO], lnkI[LARGO], lnkE[LARGO], yo[LARGO], txt[LARGO];
    BOOL escritorio = TRUE;
    rutas(dir, exe, desins, lnkI, lnkE);
    if (!dialogo(L"Instalar Marea",
                 L"Marea revisa tus programas, libera espacio, cuida tus controladores y prepara el PC para jugar.\n\n"
                 L"Se instalará solo para tu usuario. Antes de cualquier cambio importante, Marea siempre te pedirá permiso.",
                 L"Crear un acceso directo en el Escritorio", &escritorio, L"Instalar", L"Cancelar", 0)) return 0;

    while (mareaAbierta(exe)) {
        if (!dialogo(L"Marea está abierta", L"Cierra Marea y luego pulsa Reintentar.", NULL, NULL, L"Reintentar", L"Cancelar", 1)) return 0;
    }
    SHCreateDirectoryExW(NULL, dir, NULL);
    HANDLE f = CreateFileW(exe, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    DWORD n = 0;
    BOOL ok = f != INVALID_HANDLE_VALUE && WriteFile(f, marea_exe, sizeof marea_exe, &n, NULL) && n == sizeof marea_exe;
    if (f != INVALID_HANDLE_VALUE) CloseHandle(f);
    GetModuleFileNameW(NULL, yo, LARGO);
    if (!ok || !CopyFileW(yo, desins, FALSE)) {
        dialogo(L"No se pudo instalar", L"Windows no dejó guardar los archivos de Marea. Puede que el antivirus los haya bloqueado.", NULL, NULL, L"Cerrar", NULL, 1);
        return 1;
    }

    acceso(lnkI, exe, dir);
    if (escritorio) acceso(lnkE, exe, dir); else DeleteFileW(lnkE);

    HKEY k;
    if (RegCreateKeyExW(HKEY_CURRENT_USER, CLAVE, 0, NULL, 0, KEY_SET_VALUE, NULL, &k, NULL) == ERROR_SUCCESS) {
        DWORD uno = 1, kb = (DWORD)(sizeof marea_exe / 1024 + 64);
        swprintf(txt, LARGO, L"\"%ls\" /desinstalar", desins);
        RegSetValueExW(k, L"DisplayName", 0, REG_SZ, (BYTE *)NOMBRE, sizeof NOMBRE);
        RegSetValueExW(k, L"DisplayVersion", 0, REG_SZ, (BYTE *)VERSION_APP, sizeof VERSION_APP);
        RegSetValueExW(k, L"Publisher", 0, REG_SZ, (BYTE *)L"Marea", sizeof L"Marea");
        RegSetValueExW(k, L"DisplayIcon", 0, REG_SZ, (BYTE *)exe, (DWORD)((wcslen(exe) + 1) * 2));
        RegSetValueExW(k, L"InstallLocation", 0, REG_SZ, (BYTE *)dir, (DWORD)((wcslen(dir) + 1) * 2));
        RegSetValueExW(k, L"UninstallString", 0, REG_SZ, (BYTE *)txt, (DWORD)((wcslen(txt) + 1) * 2));
        RegSetValueExW(k, L"NoModify", 0, REG_DWORD, (BYTE *)&uno, 4);
        RegSetValueExW(k, L"NoRepair", 0, REG_DWORD, (BYTE *)&uno, 4);
        RegSetValueExW(k, L"EstimatedSize", 0, REG_DWORD, (BYTE *)&kb, 4);
        RegCloseKey(k);
    }
    SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, NULL, NULL);

    if (dialogo(L"Marea quedó instalada",
                L"La encontrarás en el menú Inicio" L" y, si lo elegiste, en el Escritorio.\n\nPara quitarla: Configuración > Aplicaciones > Marea > Desinstalar.",
                NULL, NULL, L"Abrir Marea", L"Cerrar", 0))
        ShellExecuteW(NULL, L"open", exe, NULL, dir, SW_SHOWNORMAL);
    return 0;
}

static int desinstalar(void) {
    wchar_t dir[LARGO], exe[LARGO], desins[LARGO], lnkI[LARGO], lnkE[LARGO], base[LARGO], ruta[LARGO], cmd[LARGO * 2];
    BOOL datos = FALSE;
    if (!esAdmin()) {
        /* Hace falta para quitar la tarea programada que Marea crea como administrador. */
        GetModuleFileNameW(NULL, ruta, LARGO);
        if ((INT_PTR)ShellExecuteW(NULL, L"runas", ruta, L"/desinstalar", NULL, SW_SHOWNORMAL) > 32) return 0;
    }
    rutas(dir, exe, desins, lnkI, lnkE);
    if (!dialogo(L"¿Desinstalar Marea?",
                 L"Se quitarán el programa y sus accesos directos. Los programas y archivos de tu PC no se tocan.",
                 L"Borrar también mis ajustes y el historial de uso", &datos, L"Desinstalar", L"Cancelar", 0)) return 0;
    while (mareaAbierta(exe)) {
        if (!dialogo(L"Marea está abierta", L"Cierra Marea y luego pulsa Reintentar.", NULL, NULL, L"Reintentar", L"Cancelar", 1)) return 0;
    }

    wcscpy(cmd, L"schtasks.exe /Delete /TN \"Marea-Uso\" /F");
    ejecutarOculto(cmd);
    HKEY k;
    if (RegOpenKeyExW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Run", 0, KEY_SET_VALUE, &k) == ERROR_SUCCESS) {
        RegDeleteValueW(k, L"MareaApp");
        RegCloseKey(k);
    }
    DeleteFileW(lnkI);
    DeleteFileW(lnkE);
    RegDeleteTreeW(HKEY_CURRENT_USER, CLAVE);

    GetEnvironmentVariableW(L"LOCALAPPDATA", base, LARGO);
    swprintf(ruta, LARGO, L"%ls\\Marea\\app", base);
    borrarCarpeta(ruta);
    if (datos) {
        swprintf(ruta, LARGO, L"%ls\\Marea", base);
        borrarCarpeta(ruta);
        GetEnvironmentVariableW(L"APPDATA", base, LARGO);
        swprintf(ruta, LARGO, L"%ls\\Marea", base);
        borrarCarpeta(ruta);
    }
    DeleteFileW(exe);
    dialogo(L"Marea se desinstaló", L"Gracias por usar Marea.", NULL, NULL, L"Cerrar", NULL, 0);

    /* El desinstalador no puede borrarse a si mismo mientras corre: lo hace cmd al cerrarse. */
    swprintf(cmd, LARGO * 2, L"cmd.exe /c ping -n 3 127.0.0.1 >nul & rmdir /s /q \"%ls\"", dir);
    STARTUPINFOW si = { sizeof si }; PROCESS_INFORMATION pi;
    if (CreateProcessW(NULL, cmd, NULL, NULL, FALSE, CREATE_NO_WINDOW, NULL, NULL, &si, &pi)) {
        CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
    }
    return 0;
}

int WINAPI wWinMain(HINSTANCE h, HINSTANCE p, PWSTR args, int show) {
    INITCOMMONCONTROLSEX icc = { sizeof icc, ICC_STANDARD_CLASSES };
    int r;
    inst = h;
    InitCommonControlsEx(&icc);
    CoInitializeEx(NULL, COINIT_APARTMENTTHREADED);
    if (args && wcsstr(args, L"/desinstalar")) r = desinstalar(); else r = instalar();
    CoUninitialize();
    return r;
}
