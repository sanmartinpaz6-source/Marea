
param([switch]$Registrar, [switch]$Bucle)

# =====================================================================
#  Marea - Optimizador de PC
#  Ventana para revisar las aplicaciones instaladas, ver cual esta
#  gastando RAM y disco, y marcarlas para BORRAR u OPTIMIZAR.
#  Windows PowerShell 5.1. Sin modulos externos, sin permisos de admin.
# =====================================================================

$script:RutaPs1 = ''
try { $script:RutaPs1 = [string]$PSCommandPath } catch { }
if ([string]::IsNullOrWhiteSpace($script:RutaPs1)) {
    try { $script:RutaPs1 = [string]$MyInvocation.MyCommand.Path } catch { }
}
if ([string]::IsNullOrWhiteSpace($script:RutaPs1)) {
    # Compilado como .exe: PowerShell no da la ruta del script, asi que la
    # sacamos del propio proceso (Marea.exe).
    try { $script:RutaPs1 = [string][System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName } catch { }
}
$script:CarpetaApp = ''
if (-not [string]::IsNullOrWhiteSpace($script:RutaPs1)) {
    try { $script:CarpetaApp = [string][IO.Path]::GetDirectoryName($script:RutaPs1) } catch { }
}
$script:RutaIcono = ''
if (-not [string]::IsNullOrWhiteSpace($script:CarpetaApp)) {
    try {
        $candidato = Join-Path $script:CarpetaApp 'marea.ico'
        if (Test-Path -LiteralPath $candidato) { $script:RutaIcono = $candidato }
    } catch { }
}

$script:Lanzador = ''
try {
    $nota = Join-Path $script:CarpetaApp 'exe.txt'
    if (Test-Path -LiteralPath $nota) {
        $posible = ([string](Get-Content -LiteralPath $nota -Encoding UTF8 -TotalCount 1)).Trim()
        if ($posible -ne '' -and (Test-Path -LiteralPath $posible)) { $script:Lanzador = $posible }
    }
} catch { $script:Lanzador = '' }

$script:SoyExe = $false
try { if ([string]$script:RutaPs1 -like '*.exe') { $script:SoyExe = $true } } catch { $script:SoyExe = $false }

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$ErrorActionPreference = 'Continue'

# =====================================================================
#  LA VENTANA DE POWERSHELL
#  Marea es una ventana, no una consola. Si la abrieron los lanzadores
#  (Marea.vbs o Marea.cmd), escondemos la consola de PowerShell y su
#  boton de la barra de tareas. Si alguien corre el .ps1 a mano desde su
#  propia consola, no se toca nada.
# =====================================================================
$script:ConsolaOculta = $false

function Hide-Consola {
    try {
        $marca = ''
        try { $marca = [string]$env:MAREA_OCULTA } catch { $marca = '' }
        if ($marca -ne '1') { return }
        if (-not ('Marea.Consola' -as [type])) {
            Add-Type -Namespace Marea -Name Consola -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("kernel32.dll")]
public static extern System.IntPtr GetConsoleWindow();
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern bool ShowWindow(System.IntPtr hWnd, int nCmdShow);
'@
        }
        $h = [Marea.Consola]::GetConsoleWindow()
        if ($h -eq [System.IntPtr]::Zero) { return }
        [void][Marea.Consola]::ShowWindow($h, 0)
        $script:ConsolaOculta = $true
    } catch { }
}

# Que la consola se llame Marea y no PowerShell, por si llega a verse un instante.
try { $Host.UI.RawUI.WindowTitle = 'Marea' } catch { }

Hide-Consola

# =====================================================================
#  REGISTRO PROPIO DE USO
#  Windows no guarda el tiempo de uso de cada app, asi que lo medimos
#  nosotros: cada 5 minutos se anota que procesos tienen ventana abierta.
#  Todo queda en %APPDATA%\Marea\uso.csv
# =====================================================================
$script:RutaDatos = Join-Path $env:APPDATA 'Marea'
$script:RutaUso = Join-Path $script:RutaDatos 'uso.csv'
$script:RutaParar = Join-Path $script:RutaDatos 'parar.txt'
$script:UsoDesde = ''
$script:ResumenChequeo = ''
$script:TareaUso = 'Marea-Uso'

# =====================================================================
#  AJUSTES Y TEXTOS
#  Se guardan en %APPDATA%\Marea\ajustes.txt y se leen al abrir.
# =====================================================================
$script:RutaAjustes = Join-Path $script:RutaDatos 'ajustes.txt'
$script:VersionApp = '1.0.0'
$script:Idioma = 'es'
$script:Sonidos = $true
$script:Animaciones = $true
$script:AdminApp = $true
$script:ArranqueApp = $false
$script:VentanaApp = 'normal'
$script:PestanaApp = 'home'
$script:FilasApp = 'comodas'
$script:RefrescoApp = '0'
$script:AvisoApp = $true
$script:AltoFila = 42
$script:IdxIdioma = @{ 'en' = 0; 'it' = 1; 'de' = 2; 'ru' = 3; 'zh' = 4 }

# Vuelve a texto real los codigos \uXXXX (el archivo se queda en ASCII puro).
function U {
    param([string]$s)
    if ([string]::IsNullOrEmpty($s)) { return '' }
    if ($s.IndexOf('\u') -lt 0) { return $s }
    $sb = New-Object System.Text.StringBuilder
    $i = 0
    $n = $s.Length
    while ($i -lt $n) {
        if (($i + 5) -lt $n -and $s[$i] -eq '\' -and $s[$i + 1] -eq 'u') {
            $hex = $s.Substring($i + 2, 4)
            $ok = $true
            $cod = 0
            try { $cod = [Convert]::ToInt32($hex, 16) } catch { $ok = $false }
            if ($ok) {
                [void]$sb.Append([char]$cod)
                $i = $i + 6
                continue
            }
        }
        [void]$sb.Append($s[$i])
        $i = $i + 1
    }
    return $sb.ToString()
}

$script:TR = @{
    'Abrir' = @('Open', 'Apri', '\u00D6ffnen', '\u041E\u0442\u043A\u0440\u044B\u0442\u044C', '\u6253\u5F00')
    'Abrir al iniciar con Windows' = @('Open when Windows starts', 'Apri all avvio di Windows', 'Beim Windows-Start \u00F6ffnen', '\u041E\u0442\u043A\u0440\u044B\u0432\u0430\u0442\u044C \u043F\u0440\u0438 \u0437\u0430\u043F\u0443\u0441\u043A\u0435 Windows', '\u5F00\u673A\u65F6\u81EA\u52A8\u6253\u5F00')
    'Abrir carpeta' = @('Open folder', 'Apri cartella', 'Ordner \u00F6ffnen', '\u041E\u0442\u043A\u0440\u044B\u0442\u044C \u043F\u0430\u043F\u043A\u0443', '\u6253\u5F00\u6587\u4EF6\u5939')
    'Activar registro' = @('Start measuring', 'Avvia misura', 'Messung starten', '\u0412\u043A\u043B\u044E\u0447\u0438\u0442\u044C \u0443\u0447\u0451\u0442', '\u5F00\u542F\u8BB0\u5F55')
    'Actualizacion' = @('Actualizaciones', 'Aggiornamento', 'Actualizaciones', '\u041E\u0431\u043D\u043E\u0432\u043B\u0435\u043D\u0438\u0435', '\u66F4\u65B0')
    'Admin' = @('Admin', 'Admin', 'Admin', '\u0410\u0434\u043C\u0438\u043D', '\u7BA1\u7406\u5458')
    'Ajustes' = @('Settings', 'Impostazioni', 'Einstellungen', '\u041D\u0430\u0441\u0442\u0440\u043E\u0439\u043A\u0438', '\u8BBE\u7F6E')
    'Ajustes de Marea' = @('Marea settings', 'Impostazioni di Marea', 'Marea-Einstellungen', '\u041D\u0430\u0441\u0442\u0440\u043E\u0439\u043A\u0438 Marea', 'Marea \u8BBE\u7F6E')
    'Aleman' = @('German', 'Tedesco', 'Deutsch', '\u041D\u0435\u043C\u0435\u0446\u043A\u0438\u0439', '\u5FB7\u8BED')
    'Animaciones' = @('Animations', 'Animazioni', 'Animationen', '\u0410\u043D\u0438\u043C\u0430\u0446\u0438\u0438', '\u52A8\u753B')
    'Aplicaciones' = @('Apps', 'App', 'Apps', '\u041F\u0440\u0438\u043B\u043E\u0436\u0435\u043D\u0438\u044F', '\u5E94\u7528')
    'Aplicar' = @('Apply', 'Applica', 'Anwenden', '\u041F\u0440\u0438\u043C\u0435\u043D\u0438\u0442\u044C', '\u5E94\u7528')
    'Aplicar ahora' = @('Apply now', 'Applica ora', 'Jetzt anwenden', '\u041F\u0440\u0438\u043C\u0435\u043D\u0438\u0442\u044C \u0441\u0435\u0439\u0447\u0430\u0441', '\u7ACB\u5373\u5E94\u7528')
    'Apreta Liberar memoria: las apps que quedan abiertas de fondo sueltan la RAM que no estan usando.' = @('Press Free memory: apps left open in the background release the RAM they are not using.', 'Premi Libera memoria: le app aperte in background rilasciano la RAM che non usano.', 'Klicke Speicher freigeben: im Hintergrund offene Apps geben ungenutzten Speicher frei.', '\u041D\u0430\u0436\u043C\u0438\u0442\u0435 \u041E\u0441\u0432\u043E\u0431\u043E\u0434\u0438\u0442\u044C \u043F\u0430\u043C\u044F\u0442\u044C: \u043F\u0440\u043E\u0433\u0440\u0430\u043C\u043C\u044B \u0432 \u0444\u043E\u043D\u0435 \u043E\u0442\u0434\u0430\u0434\u0443\u0442 \u043D\u0435\u0438\u0441\u043F\u043E\u043B\u044C\u0437\u0443\u0435\u043C\u0443\u044E \u043F\u0430\u043C\u044F\u0442\u044C.', '\u70B9\u51FB\u201C\u91CA\u653E\u5185\u5B58\u201D\uFF1A\u540E\u53F0\u6253\u5F00\u7684\u7A0B\u5E8F\u4F1A\u91CA\u653E\u672A\u4F7F\u7528\u7684\u5185\u5B58\u3002')
    'Pulse la flecha de una aplicación para ver su ficha.' = @('Press the arrow on an app to see its details.', 'Premi la freccia di un\u2019app per vedere la scheda.', 'Klicke auf den Pfeil einer App f\u00FCr Details.', '\u041D\u0430\u0436\u043C\u0438\u0442\u0435 \u0441\u0442\u0440\u0435\u043B\u043A\u0443 \u0443 \u043F\u0440\u043E\u0433\u0440\u0430\u043C\u043C\u044B, \u0447\u0442\u043E\u0431\u044B \u0443\u0432\u0438\u0434\u0435\u0442\u044C \u043F\u043E\u0434\u0440\u043E\u0431\u043D\u043E\u0441\u0442\u0438.', '\u70B9\u51FB\u5E94\u7528\u65C1\u7684\u7BAD\u5934\u67E5\u770B\u8BE6\u60C5\u3002')
    'Bienvenido a Marea' = @('Welcome to Marea', 'Benvenuto in Marea', 'Willkommen bei Marea', '\u0414\u043E\u0431\u0440\u043E \u043F\u043E\u0436\u0430\u043B\u043E\u0432\u0430\u0442\u044C \u0432 Marea', '\u6B22\u8FCE\u4F7F\u7528 Marea')
    'Bienvenido a Marea. Desde aquí puede mantener su equipo al día: revisar las aplicaciones instaladas, la memoria que utilizan y lo que es seguro limpiar. Todo sale de su propio equipo, sin numeros inventados: si algo no se puede medir, te lo dice. Si buscas drivers, empeza por Update. Si la PC esta lenta, proba Boost. Y nada se borra sin que vos lo marques y confirmes. Gracias por elegir Marea.' = @('Welcome to Marea. This is your window to keep the PC up to date without fighting a hundred menus: see which apps you have, how much memory they are using and what can be cleaned without breaking anything. Everything comes from your own machine, no made-up numbers: if something cannot be measured, it tells you. Looking for drivers? Start with Update. PC feeling slow? Try Boost. And nothing is deleted unless you mark it and confirm. Thanks for choosing Marea.', 'Benvenuto in Marea. Questa \u00E8 la tua finestra per tenere il PC in ordine senza combattere con cento menu: vedi quali app hai, quanta memoria usano e cosa si pu\u00F2 pulire senza rompere nulla. Tutto viene dal tuo computer, senza numeri inventati: se qualcosa non si pu\u00F2 misurare, te lo dice. Cerchi driver? Inizia da Update. PC lento? Prova Boost. E niente si cancella se non lo segni e confermi. Grazie per aver scelto Marea.', 'Willkommen bei Marea. Das ist dein Fenster, um den PC ohne hundert Men\u00FCs aktuell zu halten: du siehst, welche Apps du hast, wie viel Speicher sie nutzen und was sich l\u00F6schen l\u00E4sst, ohne etwas zu besch\u00E4digen. Alles kommt von deinem eigenen Rechner, keine erfundenen Zahlen: was nicht messbar ist, sagt es dir. Auf der Suche nach Treibern? Fang mit Update an. PC langsam? Probier Boost. Und nichts wird gel\u00F6scht, ohne dass du es markierst und best\u00E4tigst. Danke, dass du Marea gew\u00E4hlt hast.', '\u0414\u043E\u0431\u0440\u043E \u043F\u043E\u0436\u0430\u043B\u043E\u0432\u0430\u0442\u044C \u0432 Marea. \u042D\u0442\u043E \u0432\u0430\u0448\u0435 \u043E\u043A\u043D\u043E, \u0447\u0442\u043E\u0431\u044B \u0434\u0435\u0440\u0436\u0430\u0442\u044C \u043A\u043E\u043C\u043F\u044C\u044E\u0442\u0435\u0440 \u0432 \u043F\u043E\u0440\u044F\u0434\u043A\u0435 \u0431\u0435\u0437 \u0441\u043E\u0442\u043D\u0438 \u043C\u0435\u043D\u044E: \u0432\u0438\u0434\u043D\u043E, \u043A\u0430\u043A\u0438\u0435 \u043F\u0440\u043E\u0433\u0440\u0430\u043C\u043C\u044B \u0443\u0441\u0442\u0430\u043D\u043E\u0432\u043B\u0435\u043D\u044B, \u0441\u043A\u043E\u043B\u044C\u043A\u043E \u043F\u0430\u043C\u044F\u0442\u0438 \u043E\u043D\u0438 \u0437\u0430\u043D\u0438\u043C\u0430\u044E\u0442 \u0438 \u0447\u0442\u043E \u043C\u043E\u0436\u043D\u043E \u043E\u0447\u0438\u0441\u0442\u0438\u0442\u044C, \u043D\u0438\u0447\u0435\u0433\u043E \u043D\u0435 \u0441\u043B\u043E\u043C\u0430\u0432. \u0412\u0441\u0451 \u0431\u0435\u0440\u0451\u0442\u0441\u044F \u0441 \u0432\u0430\u0448\u0435\u0433\u043E \u043A\u043E\u043C\u043F\u044C\u044E\u0442\u0435\u0440\u0430, \u0431\u0435\u0437 \u0432\u044B\u0434\u0443\u043C\u0430\u043D\u043D\u044B\u0445 \u0446\u0438\u0444\u0440: \u0435\u0441\u043B\u0438 \u0447\u0442\u043E-\u0442\u043E \u043D\u0435\u043B\u044C\u0437\u044F \u0438\u0437\u043C\u0435\u0440\u0438\u0442\u044C, \u043F\u0440\u043E\u0433\u0440\u0430\u043C\u043C\u0430 \u0442\u0430\u043A \u0438 \u0441\u043A\u0430\u0436\u0435\u0442. \u0418\u0449\u0435\u0442\u0435 \u0434\u0440\u0430\u0439\u0432\u0435\u0440\u044B? \u041D\u0430\u0447\u043D\u0438\u0442\u0435 \u0441 Update. \u041A\u043E\u043C\u043F\u044C\u044E\u0442\u0435\u0440 \u0442\u043E\u0440\u043C\u043E\u0437\u0438\u0442? \u041F\u043E\u043F\u0440\u043E\u0431\u0443\u0439\u0442\u0435 Boost. \u0418 \u043D\u0438\u0447\u0435\u0433\u043E \u043D\u0435 \u0443\u0434\u0430\u043B\u044F\u0435\u0442\u0441\u044F \u0431\u0435\u0437 \u0432\u0430\u0448\u0435\u0439 \u043E\u0442\u043C\u0435\u0442\u043A\u0438 \u0438 \u043F\u043E\u0434\u0442\u0432\u0435\u0440\u0436\u0434\u0435\u043D\u0438\u044F. \u0421\u043F\u0430\u0441\u0438\u0431\u043E, \u0447\u0442\u043E \u0432\u044B\u0431\u0440\u0430\u043B\u0438 Marea.', '\u6B22\u8FCE\u4F7F\u7528 Marea\u3002\u8FD9\u91CC\u662F\u8BA9\u4F60\u7684\u7535\u8111\u4FDD\u6301\u6574\u6D01\u7684\u7A97\u53E3\uFF0C\u4E0D\u7528\u5728\u4E00\u5806\u83DC\u5355\u91CC\u7FFB\u627E\uFF1A\u53EF\u4EE5\u770B\u5230\u88C5\u4E86\u54EA\u4E9B\u5E94\u7528\u3001\u5360\u4E86\u591A\u5C11\u5185\u5B58\uFF0C\u4EE5\u53CA\u54EA\u4E9B\u5185\u5BB9\u53EF\u4EE5\u5B89\u5168\u6E05\u7406\u3002\u6240\u6709\u6570\u636E\u90FD\u6765\u81EA\u4F60\u7684\u7535\u8111\uFF0C\u4E0D\u7F16\u9020\u6570\u5B57\uFF1A\u65E0\u6CD5\u6D4B\u91CF\u7684\u9879\u76EE\u4F1A\u76F4\u63A5\u8BF4\u660E\u3002\u60F3\u627E\u9A71\u52A8\u5C31\u4ECE Update \u5F00\u59CB\uFF0C\u7535\u8111\u53D8\u6162\u5C31\u8BD5\u8BD5 Boost\u3002\u6CA1\u6709\u4F60\u7684\u52FE\u9009\u548C\u786E\u8BA4\uFF0C\u4EC0\u4E48\u90FD\u4E0D\u4F1A\u88AB\u5220\u9664\u3002\u611F\u8C22\u9009\u62E9 Marea\u3002')
    'Limpieza' = @('Limpieza', 'Limpieza', 'Limpieza', '\u0423\u0441\u043A\u043E\u0440\u0435\u043D\u0438\u0435', '\u52A0\u901F')
    'Elija qué limpiar. Nada se elimina sin su confirmación.' = @('Deletes the cache that can be deleted and counts what was really freed.', 'Elimina la cache eliminabile e conta quanto \u00E8 stato liberato davvero.', 'L\u00F6scht den l\u00F6schbaren Cache und z\u00E4hlt, was wirklich freigegeben wurde.', '\u0423\u0434\u0430\u043B\u044F\u0435\u0442 \u043A\u044D\u0448, \u043A\u043E\u0442\u043E\u0440\u044B\u0439 \u043C\u043E\u0436\u043D\u043E \u0443\u0434\u0430\u043B\u0438\u0442\u044C, \u0438 \u0441\u0447\u0438\u0442\u0430\u0435\u0442, \u0441\u043A\u043E\u043B\u044C\u043A\u043E \u0440\u0435\u0430\u043B\u044C\u043D\u043E \u043E\u0441\u0432\u043E\u0431\u043E\u0434\u0438\u043B\u043E\u0441\u044C.', '\u5220\u9664\u53EF\u4EE5\u5220\u9664\u7684\u7F13\u5B58\uFF0C\u5E76\u7EDF\u8BA1\u5B9E\u9645\u91CA\u653E\u7684\u7A7A\u95F4\u3002')
    'Borrar' = @('Delete', 'Elimina', 'L\u00F6schen', '\u0423\u0434\u0430\u043B\u0438\u0442\u044C', '\u5220\u9664')
    'Borrar u optimizar' = @('Delete or optimize', 'Elimina o ottimizza', 'L\u00F6schen oder optimieren', '\u0423\u0434\u0430\u043B\u0438\u0442\u044C \u0438\u043B\u0438 \u043E\u043F\u0442\u0438\u043C\u0438\u0437\u0438\u0440\u043E\u0432\u0430\u0442\u044C', '\u5220\u9664\u6216\u4F18\u5316')
    'Buscando juegos instalados...' = @('Looking for installed games...', 'Cerco i giochi installati...', 'Suche installierte Spiele...', '\u0418\u0449\u0443 \u0443\u0441\u0442\u0430\u043D\u043E\u0432\u043B\u0435\u043D\u043D\u044B\u0435 \u0438\u0433\u0440\u044B...', '\u6B63\u5728\u67E5\u627E\u5DF2\u5B89\u88C5\u7684\u6E38\u620F...')
    'Buscando todos los drivers del equipo... puede tardar un minuto.' = @('Checking every driver on the PC... it can take a minute.', 'Cerco tutti i driver del PC... pu\u00F2 richiedere un minuto.', 'Pr\u00FCfe alle Treiber des PCs... kann eine Minute dauern.', '\u041F\u0440\u043E\u0432\u0435\u0440\u044F\u044E \u0432\u0441\u0435 \u0434\u0440\u0430\u0439\u0432\u0435\u0440\u044B... \u043C\u043E\u0436\u0435\u0442 \u0437\u0430\u043D\u044F\u0442\u044C \u043C\u0438\u043D\u0443\u0442\u0443.', '\u6B63\u5728\u68C0\u67E5\u5168\u90E8\u9A71\u52A8\u2026\u2026\u53EF\u80FD\u9700\u8981\u4E00\u5206\u949F\u3002')
    'Buscando...' = @('Searching...', 'Ricerca...', 'Suche...', '\u041F\u043E\u0438\u0441\u043A...', '\u6B63\u5728\u67E5\u627E...')
    'Buscar actualizaciones' = @('Check for updates', 'Cerca aggiornamenti', 'Nach Updates suchen', '\u041F\u0440\u043E\u0432\u0435\u0440\u0438\u0442\u044C \u043E\u0431\u043D\u043E\u0432\u043B\u0435\u043D\u0438\u044F', '\u68C0\u67E5\u66F4\u65B0')
    'Buscar de nuevo' = @('Search again', 'Cerca di nuovo', 'Erneut suchen', '\u0418\u0441\u043A\u0430\u0442\u044C \u0441\u043D\u043E\u0432\u0430', '\u91CD\u65B0\u67E5\u627E')
    'Buscar juegos' = @('Find games', 'Trova giochi', 'Spiele suchen', '\u041D\u0430\u0439\u0442\u0438 \u0438\u0433\u0440\u044B', '\u67E5\u627E\u6E38\u620F')
    'Cache y archivos' = @('Cache and files', 'Cache e file', 'Cache und Dateien', '\u041A\u044D\u0448 \u0438 \u0444\u0430\u0439\u043B\u044B', '\u7F13\u5B58\u4E0E\u6587\u4EF6')
    'Calculando cuanto ocupa cada cosa...' = @('Working out how much each thing takes...', 'Calcolo quanto occupa ogni cosa...', 'Berechne, wie viel jedes belegt...', '\u0421\u0447\u0438\u0442\u0430\u044E, \u0441\u043A\u043E\u043B\u044C\u043A\u043E \u0447\u0442\u043E \u0437\u0430\u043D\u0438\u043C\u0430\u0435\u0442...', '\u6B63\u5728\u8BA1\u7B97\u5404\u9879\u5360\u7528...')
    'Cancelado: no se borro nada.' = @('Cancelled: nothing was deleted.', 'Annullato: non \u00E8 stato eliminato nulla.', 'Abgebrochen: nichts gel\u00F6scht.', '\u041E\u0442\u043C\u0435\u043D\u0435\u043D\u043E: \u043D\u0438\u0447\u0435\u0433\u043E \u043D\u0435 \u0443\u0434\u0430\u043B\u0435\u043D\u043E.', '\u5DF2\u53D6\u6D88\uFF1A\u672A\u5220\u9664\u4EFB\u4F55\u5185\u5BB9\u3002')
    'Cancelar' = @('Cancel', 'Annulla', 'Abbrechen', '\u041E\u0442\u043C\u0435\u043D\u0430', '\u53D6\u6D88')
    'Candidata' = @('Candidate', 'Candidata', 'Kandidat', '\u041A\u0430\u043D\u0434\u0438\u0434\u0430\u0442', '\u5019\u9009')
    'Carpeta' = @('Folder', 'Cartella', 'Ordner', '\u041F\u0430\u043F\u043A\u0430', '\u6587\u4EF6\u5939')
    'Cerrar' = @('Close', 'Chiudi', 'Schlie\u00DFen', '\u0417\u0430\u043A\u0440\u044B\u0442\u044C', '\u5173\u95ED')
    'Diagnóstico' = @('Check-up', 'Controllo', 'Pr\u00FCfung', '\u041F\u0440\u043E\u0432\u0435\u0440\u043A\u0430', '\u68C0\u67E5')
    'Chequeo de la PC' = @('PC check-up', 'Controllo del PC', 'PC-Pr\u00FCfung', '\u041F\u0440\u043E\u0432\u0435\u0440\u043A\u0430 \u041F\u041A', '\u7535\u8111\u68C0\u67E5')
    'Chequeo listo.' = @('Check-up ready.', 'Controllo pronto.', 'Pr\u00FCfung fertig.', '\u041F\u0440\u043E\u0432\u0435\u0440\u043A\u0430 \u0433\u043E\u0442\u043E\u0432\u0430.', '\u68C0\u67E5\u5B8C\u6210\u3002')
    'Chino simplificado' = @('Simplified Chinese', 'Cinese semplificato', 'Chinesisch (vereinfacht)', '\u041A\u0438\u0442\u0430\u0439\u0441\u043A\u0438\u0439 (\u0443\u043F\u0440\u043E\u0449\u0451\u043D\u043D\u044B\u0439)', '\u7B80\u4F53\u4E2D\u6587')
    'Clase' = @('Class', 'Classe', 'Klasse', '\u041A\u043B\u0430\u0441\u0441', '\u7C7B\u522B')
    'Confirmar' = @('Confirm', 'Conferma', 'Best\u00E4tigen', '\u041F\u043E\u0434\u0442\u0432\u0435\u0440\u0434\u0438\u0442\u044C', '\u786E\u8BA4')
    'Descargar e instalar marcados' = @('Download and install ticked', 'Scarica e installa selezionati', 'Markierte laden und installieren', '\u0421\u043A\u0430\u0447\u0430\u0442\u044C \u0438 \u0443\u0441\u0442\u0430\u043D\u043E\u0432\u0438\u0442\u044C \u043E\u0442\u043C\u0435\u0447\u0435\u043D\u043D\u044B\u0435', '\u4E0B\u8F7D\u5E76\u5B89\u88C5\u5DF2\u52FE\u9009\u9879')
    'Detalle' = @('Details', 'Dettaglio', 'Details', '\u041F\u043E\u0434\u0440\u043E\u0431\u043D\u043E\u0441\u0442\u0438', '\u8BE6\u60C5')
    'Detener registro' = @('Stop measuring', 'Ferma misura', 'Messung stoppen', '\u041E\u0441\u0442\u0430\u043D\u043E\u0432\u0438\u0442\u044C \u0443\u0447\u0451\u0442', '\u505C\u6B62\u8BB0\u5F55')
    'Disco' = @('Disk', 'Disco', 'Speicher', '\u0414\u0438\u0441\u043A', '\u78C1\u76D8')
    'Dispositivo' = @('Device', 'Dispositivo', 'Ger\u00E4t', '\u0423\u0441\u0442\u0440\u043E\u0439\u0441\u0442\u0432\u043E', '\u8BBE\u5907')
    'Donde' = @('Where', 'Dove', 'Wo', '\u0413\u0434\u0435', '\u4F4D\u7F6E')
    'Driver de video oficial:' = @('Official graphics driver:', 'Driver video ufficiale:', 'Offizieller Grafiktreiber:', '\u041E\u0444\u0438\u0446\u0438\u0430\u043B\u044C\u043D\u044B\u0439 \u0434\u0440\u0430\u0439\u0432\u0435\u0440 \u0432\u0438\u0434\u0435\u043E:', '\u5B98\u65B9\u663E\u5361\u9A71\u52A8\uFF1A')
    'Driver instalado' = @('Installed driver', 'Driver installato', 'Installierter Treiber', '\u0423\u0441\u0442\u0430\u043D\u043E\u0432\u043B\u0435\u043D\u043D\u044B\u0439 \u0434\u0440\u0430\u0439\u0432\u0435\u0440', '\u5DF2\u5B89\u88C5\u9A71\u52A8')
    'Controladores' = @('Controladores', 'Driver', 'Treiber', '\u0414\u0440\u0430\u0439\u0432\u0435\u0440\u044B', '\u9A71\u52A8\u7A0B\u5E8F')
    'Drivers instalados' = @('Installed drivers', 'Driver installati', 'Installierte Treiber', '\u0423\u0441\u0442\u0430\u043D\u043E\u0432\u043B\u0435\u043D\u043D\u044B\u0435 \u0434\u0440\u0430\u0439\u0432\u0435\u0440\u044B', '\u5DF2\u5B89\u88C5\u7684\u9A71\u52A8')
    'Drivers que faltan' = @('Missing drivers', 'Driver mancanti', 'Fehlende Treiber', '\u041D\u0435 \u0445\u0432\u0430\u0442\u0430\u0435\u0442 \u0434\u0440\u0430\u0439\u0432\u0435\u0440\u043E\u0432', '\u5F85\u66F4\u65B0\u9A71\u52A8')
    'Ejecutar como administrador' = @('Run as administrator', 'Esegui come amministratore', 'Als Administrator ausf\u00FChren', '\u0417\u0430\u043F\u0443\u0441\u043A\u0430\u0442\u044C \u043E\u0442 \u0430\u0434\u043C\u0438\u043D\u0438\u0441\u0442\u0440\u0430\u0442\u043E\u0440\u0430', '\u4EE5\u7BA1\u7406\u5458\u8EAB\u4EFD\u8FD0\u884C')
    'Eliminar drivers repetidos: APAGADO' = @('Delete duplicate drivers: OFF', 'Elimina driver duplicati: SPENTO', 'Doppelte Treiber l\u00F6schen: AUS', '\u0423\u0434\u0430\u043B\u044F\u0442\u044C \u0434\u0443\u0431\u043B\u0438\u043A\u0430\u0442\u044B \u0434\u0440\u0430\u0439\u0432\u0435\u0440\u043E\u0432: \u0412\u042B\u041A\u041B', '\u5220\u9664\u91CD\u590D\u9A71\u52A8\uFF1A\u5173')
    'Eliminar drivers repetidos: PRENDIDO' = @('Delete duplicate drivers: ON', 'Elimina driver duplicati: ACCESO', 'Doppelte Treiber l\u00F6schen: AN', '\u0423\u0434\u0430\u043B\u044F\u0442\u044C \u0434\u0443\u0431\u043B\u0438\u043A\u0430\u0442\u044B \u0434\u0440\u0430\u0439\u0432\u0435\u0440\u043E\u0432: \u0412\u041A\u041B', '\u5220\u9664\u91CD\u590D\u9A71\u52A8\uFF1A\u5F00')
    'Espanol' = @('Spanish', 'Spagnolo', 'Spanisch', '\u0418\u0441\u043F\u0430\u043D\u0441\u043A\u0438\u0439', '\u897F\u73ED\u7259\u8BED')
    'Estado' = @('Status', 'Stato', 'Status', '\u0421\u043E\u0441\u0442\u043E\u044F\u043D\u0438\u0435', '\u72B6\u6001')
    'Estas opciones se guardan solas.' = @('These options save themselves.', 'Queste opzioni si salvano da sole.', 'Diese Optionen werden automatisch gespeichert.', '\u042D\u0442\u0438 \u043F\u0430\u0440\u0430\u043C\u0435\u0442\u0440\u044B \u0441\u043E\u0445\u0440\u0430\u043D\u044F\u044E\u0442\u0441\u044F \u0441\u0430\u043C\u0438.', '\u8FD9\u4E9B\u9009\u9879\u4F1A\u81EA\u52A8\u4FDD\u5B58\u3002')
    'Fecha' = @('Date', 'Data', 'Datum', '\u0414\u0430\u0442\u0430', '\u65E5\u671F')
    'Filtrar' = @('Filter', 'Filtra', 'Filtern', '\u0424\u0438\u043B\u044C\u0442\u0440', '\u7B5B\u9009')
    'Juegos' = @('Games', 'Giochi', 'Spiele', '\u0418\u0433\u0440\u044B', '\u6E38\u620F')
    'Gracias por elegir Marea' = @('Thanks for choosing Marea', 'Grazie per aver scelto Marea', 'Danke, dass du Marea gew\u00E4hlt hast', '\u0421\u043F\u0430\u0441\u0438\u0431\u043E, \u0447\u0442\u043E \u0432\u044B\u0431\u0440\u0430\u043B\u0438 Marea', '\u611F\u8C22\u60A8\u9009\u62E9 Marea')
    'Guardado' = @('Saved', 'Salvato', 'Gespeichert', '\u0421\u043E\u0445\u0440\u0430\u043D\u0435\u043D\u043E', '\u5DF2\u4FDD\u5B58')
    'Hay otra tarea en curso. Intente de nuevo en unos segundos.' = @('Another task is running. Try again in a few seconds.', 'C\u2019\u00E8 un\u2019altra operazione in corso. Riprova tra qualche secondo.', 'Eine andere Aufgabe l\u00E4uft. Versuche es in ein paar Sekunden erneut.', '\u0418\u0434\u0451\u0442 \u0434\u0440\u0443\u0433\u0430\u044F \u0437\u0430\u0434\u0430\u0447\u0430. \u041F\u043E\u043F\u0440\u043E\u0431\u0443\u0439\u0442\u0435 \u0447\u0435\u0440\u0435\u0437 \u043D\u0435\u0441\u043A\u043E\u043B\u044C\u043A\u043E \u0441\u0435\u043A\u0443\u043D\u0434.', '\u53E6\u4E00\u9879\u4EFB\u52A1\u6B63\u5728\u8FDB\u884C\u3002\u8BF7\u7A0D\u540E\u91CD\u8BD5\u3002')
    'Idioma' = @('Language', 'Lingua', 'Sprache', '\u042F\u0437\u044B\u043A', '\u8BED\u8A00')
    'Ingles' = @('English', 'Inglese', 'Englisch', '\u0410\u043D\u0433\u043B\u0438\u0439\u0441\u043A\u0438\u0439', '\u82F1\u8BED')
    'Inicio' = @('Home', 'Home', 'Start', '\u0413\u043B\u0430\u0432\u043D\u0430\u044F', '\u4E3B\u9875')
    'Instalar drivers necesita permiso de administrador. Use el botón Reiniciar como administrador e inténtelo de nuevo.' = @('Installing drivers needs administrator rights. Use Restart as administrator and try again.', 'Installare driver richiede i permessi di amministratore. Usa Riavvia come amministratore e riprova.', 'Treiber installieren braucht Administratorrechte. Nutze \u201EAls Administrator neu starten\u201C und versuche es erneut.', '\u0414\u043B\u044F \u0443\u0441\u0442\u0430\u043D\u043E\u0432\u043A\u0438 \u0434\u0440\u0430\u0439\u0432\u0435\u0440\u043E\u0432 \u043D\u0443\u0436\u043D\u044B \u043F\u0440\u0430\u0432\u0430 \u0430\u0434\u043C\u0438\u043D\u0438\u0441\u0442\u0440\u0430\u0442\u043E\u0440\u0430. \u041D\u0430\u0436\u043C\u0438\u0442\u0435 \u00AB\u041F\u0435\u0440\u0435\u0437\u0430\u043F\u0443\u0441\u0442\u0438\u0442\u044C \u043E\u0442 \u0430\u0434\u043C\u0438\u043D\u0438\u0441\u0442\u0440\u0430\u0442\u043E\u0440\u0430\u00BB \u0438 \u043F\u043E\u043F\u0440\u043E\u0431\u0443\u0439\u0442\u0435 \u0441\u043D\u043E\u0432\u0430.', '\u5B89\u88C5\u9A71\u52A8\u9700\u8981\u7BA1\u7406\u5458\u6743\u9650\u3002\u8BF7\u4F7F\u7528\u201C\u4EE5\u7BA1\u7406\u5458\u8EAB\u4EFD\u91CD\u542F\u201D\u540E\u91CD\u8BD5\u3002')
    'Italiano' = @('Italian', 'Italiano', 'Italienisch', '\u0418\u0442\u0430\u043B\u044C\u044F\u043D\u0441\u043A\u0438\u0439', '\u610F\u5927\u5229\u8BED')
    'Juego' = @('Game', 'Gioco', 'Spiel', '\u0418\u0433\u0440\u0430', '\u6E38\u620F')
    'Juegos instalados' = @('Installed games', 'Giochi installati', 'Installierte Spiele', '\u0423\u0441\u0442\u0430\u043D\u043E\u0432\u043B\u0435\u043D\u043D\u044B\u0435 \u0438\u0433\u0440\u044B', '\u5DF2\u5B89\u88C5\u7684\u6E38\u620F')
    'Leyendo el sistema...' = @('Reading the system...', 'Leggo il sistema...', 'Lese das System...', '\u0427\u0438\u0442\u0430\u044E \u0441\u0438\u0441\u0442\u0435\u043C\u0443...', '\u6B63\u5728\u8BFB\u53D6\u7CFB\u7EDF...')
    'Leyendo la memoria de los procesos...' = @('Reading process memory...', 'Leggo la memoria dei processi...', 'Lese Prozessspeicher...', '\u0427\u0438\u0442\u0430\u044E \u043F\u0430\u043C\u044F\u0442\u044C \u043F\u0440\u043E\u0446\u0435\u0441\u0441\u043E\u0432...', '\u6B63\u5728\u8BFB\u53D6\u8FDB\u7A0B\u5185\u5B58...')
    'Leyendo los drivers instalados...' = @('Reading installed drivers...', 'Leggo i driver installati...', 'Lese installierte Treiber...', '\u0427\u0438\u0442\u0430\u044E \u0443\u0441\u0442\u0430\u043D\u043E\u0432\u043B\u0435\u043D\u043D\u044B\u0435 \u0434\u0440\u0430\u0439\u0432\u0435\u0440\u044B...', '\u6B63\u5728\u8BFB\u53D6\u5DF2\u5B89\u88C5\u7684\u9A71\u52A8...')
    'Libere memoria solo de los programas que usted marque.' = @('Frees the RAM that apps are holding without using.', 'Libera la RAM che le app occupano senza usarla.', 'Gibt den Arbeitsspeicher frei, den Apps belegen, ohne ihn zu nutzen.', '\u041E\u0441\u0432\u043E\u0431\u043E\u0436\u0434\u0430\u0435\u0442 \u043F\u0430\u043C\u044F\u0442\u044C, \u043A\u043E\u0442\u043E\u0440\u0443\u044E \u043F\u0440\u043E\u0433\u0440\u0430\u043C\u043C\u044B \u0434\u0435\u0440\u0436\u0430\u0442 \u0431\u0435\u0437 \u043F\u043E\u043B\u044C\u0437\u044B.', '\u91CA\u653E\u7A0B\u5E8F\u5360\u7528\u4F46\u672A\u4F7F\u7528\u7684\u5185\u5B58\u3002')
    'Liberando memoria...' = @('Freeing memory...', 'Libero memoria...', 'Gebe Speicher frei...', '\u041E\u0441\u0432\u043E\u0431\u043E\u0436\u0434\u0430\u044E \u043F\u0430\u043C\u044F\u0442\u044C...', '\u6B63\u5728\u91CA\u653E\u5185\u5B58...')
    'Liberando...' = @('Freeing...', 'Liberando...', 'Gebe frei...', '\u041E\u0441\u0432\u043E\u0431\u043E\u0436\u0434\u0430\u044E...', '\u6B63\u5728\u91CA\u653E...')
    'Liberar espacio y RAM' = @('Free space and RAM', 'Libera spazio e RAM', 'Speicher und RAM', '\u041C\u0435\u0441\u0442\u043E \u0438 \u043F\u0430\u043C\u044F\u0442\u044C', '\u91CA\u653E\u7A7A\u95F4\u4E0E\u5185\u5B58')
    'Liberar memoria' = @('Free memory', 'Libera memoria', 'Speicher freigeben', '\u041E\u0441\u0432\u043E\u0431\u043E\u0434\u0438\u0442\u044C \u043F\u0430\u043C\u044F\u0442\u044C', '\u91CA\u653E\u5185\u5B58')
    'Limpiando...' = @('Cleaning...', 'Pulizia...', 'Bereinige...', '\u041E\u0447\u0438\u0441\u0442\u043A\u0430...', '\u6B63\u5728\u6E05\u7406...')
    'Limpiar seleccionados' = @('Clean ticked', 'Pulisci selezionati', 'Markierte bereinigen', '\u041E\u0447\u0438\u0441\u0442\u0438\u0442\u044C \u043E\u0442\u043C\u0435\u0447\u0435\u043D\u043D\u043E\u0435', '\u6E05\u7406\u5DF2\u52FE\u9009\u9879')
    'Listo.' = @('Ready.', 'Pronto.', 'Bereit.', '\u0413\u043E\u0442\u043E\u0432\u043E.', '\u5C31\u7EEA\u3002')
    'Los juegos que tengas instalados por Steam, Epic, GOG, Battle.net o Riot.' = @('The games you have installed from Steam, Epic, GOG, Battle.net or Riot.', 'I giochi installati da Steam, Epic, GOG, Battle.net o Riot.', 'Die Spiele, die du \u00FCber Steam, Epic, GOG, Battle.net oder Riot installiert hast.', '\u0418\u0433\u0440\u044B, \u0443\u0441\u0442\u0430\u043D\u043E\u0432\u043B\u0435\u043D\u043D\u044B\u0435 \u0447\u0435\u0440\u0435\u0437 Steam, Epic, GOG, Battle.net \u0438\u043B\u0438 Riot.', '\u60A8\u901A\u8FC7 Steam\u3001Epic\u3001GOG\u3001Battle.net \u6216 Riot \u5B89\u88C5\u7684\u6E38\u620F\u3002')
    'Marea' = @('Marea', 'Marea', 'Marea', 'Marea', 'Marea')
    'Marea - Optimizador de PC' = @('Marea - PC Optimizer', 'Marea - Ottimizzatore PC', 'Marea - PC-Optimierer', 'Marea - \u041E\u043F\u0442\u0438\u043C\u0438\u0437\u0430\u0442\u043E\u0440 \u041F\u041A', 'Marea - \u7535\u8111\u4F18\u5316')
    'Memoria RAM' = @('Memory (RAM)', 'Memoria RAM', 'Arbeitsspeicher', '\u041F\u0430\u043C\u044F\u0442\u044C (\u041E\u0417\u0423)', '\u5185\u5B58 (RAM)')
    'No encontre juegos instalados por Steam, Epic, GOG, Battle.net ni Riot en este PC.' = @('No games from Steam, Epic, GOG, Battle.net or Riot were found on this PC.', 'Nessun gioco da Steam, Epic, GOG, Battle.net o Riot trovato su questo PC.', 'Keine Spiele von Steam, Epic, GOG, Battle.net oder Riot auf diesem PC gefunden.', '\u0418\u0433\u0440\u044B \u043E\u0442 Steam, Epic, GOG, Battle.net \u0438\u043B\u0438 Riot \u043D\u0435 \u043D\u0430\u0439\u0434\u0435\u043D\u044B \u043D\u0430 \u044D\u0442\u043E\u043C \u041F\u041A.', '\u5728\u6B64\u7535\u8111\u4E0A\u672A\u627E\u5230\u6765\u81EA Steam\u3001Epic\u3001GOG\u3001Battle.net \u6216 Riot \u7684\u6E38\u620F\u3002')
    'No hay copias viejas repetidas para borrar.' = @('There are no old duplicate copies to delete.', 'Non ci sono copie vecchie duplicate da eliminare.', 'Es gibt keine alten doppelten Kopien zum L\u00F6schen.', '\u041D\u0435\u0442 \u0441\u0442\u0430\u0440\u044B\u0445 \u043A\u043E\u043F\u0438\u0439 \u0434\u043B\u044F \u0443\u0434\u0430\u043B\u0435\u043D\u0438\u044F.', '\u6CA1\u6709\u53EF\u5220\u9664\u7684\u65E7\u91CD\u590D\u526F\u672C\u3002')
    'No hay nada marcado.' = @('Nothing is ticked.', 'Non c\u00E8 niente selezionato.', 'Nichts ausgew\u00E4hlt.', '\u041D\u0438\u0447\u0435\u0433\u043E \u043D\u0435 \u043E\u0442\u043C\u0435\u0447\u0435\u043D\u043E.', '\u672A\u52FE\u9009\u4EFB\u4F55\u9879\u3002')
    'No marcaste ninguna actualización.' = @('You did not tick any update.', 'Non hai selezionato aggiornamenti.', 'Du hast kein Update ausgew\u00E4hlt.', '\u0412\u044B \u043D\u0435 \u043E\u0442\u043C\u0435\u0442\u0438\u043B\u0438 \u043D\u0438 \u043E\u0434\u043D\u043E\u0433\u043E \u043E\u0431\u043D\u043E\u0432\u043B\u0435\u043D\u0438\u044F.', '\u672A\u52FE\u9009\u4EFB\u4F55\u66F4\u65B0\u3002')
    'No pude completar el borrado.' = @('Could not finish deleting.', 'Non ho potuto completare l\u2019eliminazione.', 'L\u00F6schen konnte nicht abgeschlossen werden.', '\u041D\u0435 \u0443\u0434\u0430\u043B\u043E\u0441\u044C \u0437\u0430\u0432\u0435\u0440\u0448\u0438\u0442\u044C \u0443\u0434\u0430\u043B\u0435\u043D\u0438\u0435.', '\u65E0\u6CD5\u5B8C\u6210\u5220\u9664\u3002')
    'No pude completar la limpieza.' = @('Could not finish cleaning.', 'Non ho potuto completare la pulizia.', 'Bereinigung konnte nicht abgeschlossen werden.', '\u041D\u0435 \u0443\u0434\u0430\u043B\u043E\u0441\u044C \u0437\u0430\u0432\u0435\u0440\u0448\u0438\u0442\u044C \u043E\u0447\u0438\u0441\u0442\u043A\u0443.', '\u65E0\u6CD5\u5B8C\u6210\u6E05\u7406\u3002')
    'No pude leer la lista de juegos.' = @('Could not read the game list.', 'Non ho potuto leggere la lista dei giochi.', 'Spieleliste konnte nicht gelesen werden.', '\u041D\u0435 \u0443\u0434\u0430\u043B\u043E\u0441\u044C \u043F\u0440\u043E\u0447\u0438\u0442\u0430\u0442\u044C \u0441\u043F\u0438\u0441\u043E\u043A \u0438\u0433\u0440.', '\u65E0\u6CD5\u8BFB\u53D6\u6E38\u620F\u5217\u8868\u3002')
    'No pude leer la memoria de los procesos.' = @('Could not read process memory.', 'Non ho potuto leggere la memoria dei processi.', 'Prozessspeicher konnte nicht gelesen werden.', '\u041D\u0435 \u0443\u0434\u0430\u043B\u043E\u0441\u044C \u043F\u0440\u043E\u0447\u0438\u0442\u0430\u0442\u044C \u043F\u0430\u043C\u044F\u0442\u044C \u043F\u0440\u043E\u0446\u0435\u0441\u0441\u043E\u0432.', '\u65E0\u6CD5\u8BFB\u53D6\u8FDB\u7A0B\u5185\u5B58\u3002')
    'No pude leer los drivers del equipo.' = @('Could not read the drivers on this PC.', 'Non ho potuto leggere i driver del PC.', 'Treiber des PCs konnten nicht gelesen werden.', '\u041D\u0435 \u0443\u0434\u0430\u043B\u043E\u0441\u044C \u043F\u0440\u043E\u0447\u0438\u0442\u0430\u0442\u044C \u0434\u0440\u0430\u0439\u0432\u0435\u0440\u044B \u043A\u043E\u043C\u043F\u044C\u044E\u0442\u0435\u0440\u0430.', '\u65E0\u6CD5\u8BFB\u53D6\u7535\u8111\u7684\u9A71\u52A8\u3002')
    'No pude leer los drivers instalados.' = @('Could not read the installed drivers.', 'Non ho potuto leggere i driver installati.', 'Installierte Treiber konnten nicht gelesen werden.', '\u041D\u0435 \u0443\u0434\u0430\u043B\u043E\u0441\u044C \u043F\u0440\u043E\u0447\u0438\u0442\u0430\u0442\u044C \u0443\u0441\u0442\u0430\u043D\u043E\u0432\u043B\u0435\u043D\u043D\u044B\u0435 \u0434\u0440\u0430\u0439\u0432\u0435\u0440\u044B.', '\u65E0\u6CD5\u8BFB\u53D6\u5DF2\u5B89\u88C5\u7684\u9A71\u52A8\u3002')
    'No pude liberar la memoria.' = @('Could not free the memory.', 'Non ho potuto liberare la memoria.', 'Speicher konnte nicht freigegeben werden.', '\u041D\u0435 \u0443\u0434\u0430\u043B\u043E\u0441\u044C \u043E\u0441\u0432\u043E\u0431\u043E\u0434\u0438\u0442\u044C \u043F\u0430\u043C\u044F\u0442\u044C.', '\u65E0\u6CD5\u91CA\u653E\u5185\u5B58\u3002')
    'No pude medir las carpetas.' = @('Could not measure the folders.', 'Non ho potuto misurare le cartelle.', 'Ordner konnten nicht gemessen werden.', '\u041D\u0435 \u0443\u0434\u0430\u043B\u043E\u0441\u044C \u0438\u0437\u043C\u0435\u0440\u0438\u0442\u044C \u043F\u0430\u043F\u043A\u0438.', '\u65E0\u6CD5\u6D4B\u91CF\u6587\u4EF6\u5939\u3002')
    'No se pudo leer nada. Revise el detalle completo.' = @('Nothing could be read. See the full details.', 'Non si \u00E8 potuto leggere nulla. Guarda il dettaglio completo.', 'Es konnte nichts gelesen werden. Siehe volle Details.', '\u041D\u0438\u0447\u0435\u0433\u043E \u043D\u0435 \u0443\u0434\u0430\u043B\u043E\u0441\u044C \u043F\u0440\u043E\u0447\u0438\u0442\u0430\u0442\u044C. \u0421\u043C\u043E\u0442\u0440\u0438\u0442\u0435 \u043F\u043E\u0434\u0440\u043E\u0431\u043D\u043E\u0441\u0442\u0438.', '\u65E0\u6CD5\u8BFB\u53D6\u4EFB\u4F55\u5185\u5BB9\u3002\u8BF7\u67E5\u770B\u5B8C\u6574\u8BE6\u60C5\u3002')
    'No se pudo pedir permiso de administrador. Si cancelaste el aviso de Windows, puede intentarlo otra vez.' = @('Could not ask for administrator rights. If you cancelled the Windows prompt, you can try again.', 'Non \u00E8 stato possibile chiedere i permessi di amministratore. Se hai annullato l\u2019avviso di Windows, puoi riprovare.', 'Administratorrechte konnten nicht angefordert werden. Wenn du die Windows-Abfrage abgebrochen hast, versuche es erneut.', '\u041D\u0435 \u0443\u0434\u0430\u043B\u043E\u0441\u044C \u0437\u0430\u043F\u0440\u043E\u0441\u0438\u0442\u044C \u043F\u0440\u0430\u0432\u0430 \u0430\u0434\u043C\u0438\u043D\u0438\u0441\u0442\u0440\u0430\u0442\u043E\u0440\u0430. \u0415\u0441\u043B\u0438 \u0432\u044B \u043E\u0442\u043C\u0435\u043D\u0438\u043B\u0438 \u0437\u0430\u043F\u0440\u043E\u0441 Windows, \u043F\u043E\u043F\u0440\u043E\u0431\u0443\u0439\u0442\u0435 \u0441\u043D\u043E\u0432\u0430.', '\u65E0\u6CD5\u8BF7\u6C42\u7BA1\u7406\u5458\u6743\u9650\u3002\u82E5\u5DF2\u53D6\u6D88 Windows \u63D0\u793A\uFF0C\u53EF\u518D\u6B21\u5C1D\u8BD5\u3002')
    'Nombre' = @('Name', 'Nome', 'Name', '\u041D\u0430\u0437\u0432\u0430\u043D\u0438\u0435', '\u540D\u79F0')
    'Nota' = @('Note', 'Nota', 'Notiz', '\u0417\u0430\u043C\u0435\u0442\u043A\u0430', '\u5907\u6CE8')
    'OPTIMIZADOR DE PC' = @('PC OPTIMIZER', 'OTTIMIZZATORE PC', 'PC-OPTIMIERER', '\u041E\u041F\u0422\u0418\u041C\u0418\u0417\u0410\u0422\u041E\u0420 \u041F\u041A', '\u7535\u8111\u4F18\u5316')
    'Ocupa' = @('Size', 'Occupato', 'Belegt', '\u0417\u0430\u043D\u044F\u0442\u043E', '\u5360\u7528')
    'Optimizar' = @('Optimize', 'Ottimizza', 'Optimieren', '\u041E\u043F\u0442\u0438\u043C\u0438\u0437\u0438\u0440\u043E\u0432\u0430\u0442\u044C', '\u4F18\u5316')
    'Ordenar:' = @('Sort:', 'Ordina:', 'Sortieren:', '\u0421\u043E\u0440\u0442\u0438\u0440\u043E\u0432\u043A\u0430:', '\u6392\u5E8F\uFF1A')
    'Oscuro' = @('Dark', 'Scuro', 'Dunkel', '\u0422\u0451\u043C\u043D\u0430\u044F', '\u6DF1\u8272')
    'Paquete' = @('Package', 'Pacchetto', 'Paket', '\u041F\u0430\u043A\u0435\u0442', '\u9A71\u52A8\u5305')
    'Para confirmar escribe SI en la casilla:' = @('To confirm, type SI in the box:', 'Per confermare scrivi SI nella casella:', 'Zum Best\u00E4tigen SI in das Feld schreiben:', '\u0414\u043B\u044F \u043F\u043E\u0434\u0442\u0432\u0435\u0440\u0436\u0434\u0435\u043D\u0438\u044F \u0432\u0432\u0435\u0434\u0438\u0442\u0435 SI \u0432 \u043F\u043E\u043B\u0435:', '\u8BF7\u8F93\u5165 SI \u4EE5\u786E\u8BA4\uFF1A')
    'Proceso' = @('Process', 'Processo', 'Prozess', '\u041F\u0440\u043E\u0446\u0435\u0441\u0441', '\u8FDB\u7A0B')
    'Proveedor' = @('Provider', 'Fornitore', 'Anbieter', '\u041F\u043E\u0441\u0442\u0430\u0432\u0449\u0438\u043A', '\u63D0\u4F9B\u5546')
    'Elemento' = @('What gets deleted', 'Cosa viene eliminato', 'Was gel\u00F6scht wird', '\u0427\u0442\u043E \u0443\u0434\u0430\u043B\u044F\u0435\u0442\u0441\u044F', '\u5220\u9664\u5185\u5BB9')
    'RAM' = @('RAM', 'RAM', 'RAM', '\u041E\u0417\u0423', '\u5185\u5B58')
    'RAM antes' = @('RAM before', 'RAM prima', 'RAM vorher', '\u041E\u0417\u0423 \u0434\u043E', '\u5185\u5B58\uFF08\u524D\uFF09')
    'RAM despues' = @('RAM after', 'RAM dopo', 'RAM nachher', '\u041E\u0417\u0423 \u043F\u043E\u0441\u043B\u0435', '\u5185\u5B58\uFF08\u540E\uFF09')
    'RAM: midiendo...' = @('RAM: measuring...', 'RAM: misura...', 'RAM: messe...', '\u041E\u0417\u0423: \u0438\u0437\u043C\u0435\u0440\u044F\u044E...', '\u5185\u5B58\uFF1A\u6D4B\u91CF\u4E2D...')
    'Refrescar' = @('Refresh', 'Aggiorna', 'Aktualisieren', '\u041E\u0431\u043D\u043E\u0432\u0438\u0442\u044C', '\u5237\u65B0')
    'Reiniciar Marea ahora' = @('Restart Marea now', 'Riavvia Marea ora', 'Marea jetzt neu starten', '\u041F\u0435\u0440\u0435\u0437\u0430\u043F\u0443\u0441\u0442\u0438\u0442\u044C Marea', '\u7ACB\u5373\u91CD\u542F Marea')
    'Reiniciar como administrador' = @('Restart as administrator', 'Riavvia come amministratore', 'Als Administrator neu starten', '\u041F\u0435\u0440\u0435\u0437\u0430\u043F\u0443\u0441\u0442\u0438\u0442\u044C \u043E\u0442 \u0430\u0434\u043C\u0438\u043D\u0438\u0441\u0442\u0440\u0430\u0442\u043E\u0440\u0430', '\u4EE5\u7BA1\u7406\u5458\u8EAB\u4EFD\u91CD\u542F')
    'Resultado' = @('Result', 'Risultato', 'Ergebnis', '\u0420\u0435\u0437\u0443\u043B\u044C\u0442\u0430\u0442', '\u7ED3\u679C')
    'Resumen' = @('Summary', 'Riepilogo', '\u00DCbersicht', '\u0418\u0442\u043E\u0433', '\u6458\u8981')
    'Revisando la PC...' = @('Checking the PC...', 'Controllo il PC...', 'Pr\u00FCfe den PC...', '\u041F\u0440\u043E\u0432\u0435\u0440\u044F\u044E \u041F\u041A...', '\u6B63\u5728\u68C0\u67E5\u7535\u8111...')
    'Ruso' = @('Russian', 'Russo', 'Russisch', '\u0420\u0443\u0441\u0441\u043A\u0438\u0439', '\u4FC4\u8BED')
    'Sacando los pescados...' = @('Taking the fish out...', 'Tiro su i pesci...', 'Hole die Fische raus...', '\u0412\u044B\u0442\u0430\u0441\u043A\u0438\u0432\u0430\u044E \u0440\u044B\u0431\u0443...', '\u6B63\u5728\u635E\u9C7C...')
    'Salir' = @('Exit', 'Esci', 'Beenden', '\u0412\u044B\u0445\u043E\u0434', '\u9000\u51FA')
    'Se aplica al reiniciar Marea.' = @('Applied when Marea restarts.', 'Si applica al riavvio di Marea.', 'Wird beim Neustart von Marea \u00FCbernommen.', '\u041F\u0440\u0438\u043C\u0435\u043D\u044F\u0435\u0442\u0441\u044F \u043F\u043E\u0441\u043B\u0435 \u043F\u0435\u0440\u0435\u0437\u0430\u043F\u0443\u0441\u043A\u0430 Marea.', '\u91CD\u542F Marea \u540E\u751F\u6548\u3002')
    'Se corto la cola de instalacion. Intente de nuevo.' = @('The install queue was cut off. Try again.', 'La coda di installazione si \u00E8 interrotta. Riprova.', 'Die Installationswarteschlange brach ab. Versuche es erneut.', '\u041E\u0447\u0435\u0440\u0435\u0434\u044C \u0443\u0441\u0442\u0430\u043D\u043E\u0432\u043A\u0438 \u043F\u0440\u0435\u0440\u0432\u0430\u043B\u0430\u0441\u044C. \u041F\u043E\u043F\u0440\u043E\u0431\u0443\u0439\u0442\u0435 \u0441\u043D\u043E\u0432\u0430.', '\u5B89\u88C5\u961F\u5217\u4E2D\u65AD\u3002\u8BF7\u91CD\u8BD5\u3002')
    'Sin buscar todavía.' = @('Not searched yet.', 'Non ancora cercato.', 'Noch nicht gesucht.', '\u041F\u043E\u043A\u0430 \u043D\u0435 \u0438\u0441\u043A\u0430\u043B\u0438.', '\u5C1A\u672A\u67E5\u627E\u3002')
    'Sin leer todavía.' = @('Not read yet.', 'Non ancora letto.', 'Noch nicht gelesen.', '\u041F\u043E\u043A\u0430 \u043D\u0435 \u043F\u0440\u043E\u0447\u0438\u0442\u0430\u043D\u043E.', '\u5C1A\u672A\u8BFB\u53D6\u3002')
    'Sin medir todavía.' = @('Not measured yet.', 'Non ancora misurato.', 'Noch nicht gemessen.', '\u041F\u043E\u043A\u0430 \u043D\u0435 \u0438\u0437\u043C\u0435\u0440\u0435\u043D\u043E.', '\u5C1A\u672A\u6D4B\u91CF\u3002')
    'Solo borra copias viejas repetidas del mismo driver. Nunca toca el driver que esta en uso.' = @('Only deletes old duplicate copies of the same driver. Never touches the driver in use.', 'Elimina solo le copie vecchie duplicate dello stesso driver. Non tocca mai il driver in uso.', 'L\u00F6scht nur alte doppelte Kopien desselben Treibers. Der benutzte Treiber bleibt unber\u00FChrt.', '\u0423\u0434\u0430\u043B\u044F\u0435\u0442 \u0442\u043E\u043B\u044C\u043A\u043E \u0441\u0442\u0430\u0440\u044B\u0435 \u043A\u043E\u043F\u0438\u0438 \u0442\u043E\u0433\u043E \u0436\u0435 \u0434\u0440\u0430\u0439\u0432\u0435\u0440\u0430. \u0418\u0441\u043F\u043E\u043B\u044C\u0437\u0443\u0435\u043C\u044B\u0439 \u0434\u0440\u0430\u0439\u0432\u0435\u0440 \u043D\u0435 \u0442\u0440\u043E\u0433\u0430\u0435\u0442.', '\u53EA\u5220\u9664\u540C\u4E00\u9A71\u52A8\u7684\u65E7\u91CD\u590D\u526F\u672C\uFF0C\u7EDD\u4E0D\u89E6\u78B0\u6B63\u5728\u4F7F\u7528\u7684\u9A71\u52A8\u3002')
    'Solo juegos de esas tiendas. El tamaño se muestra cuando la tienda lo informa (Steam); en las demás queda vacío porque Windows no lo guarda.' = @('Only games from those stores. Size shows when the store reports it (Steam); elsewhere it stays empty because Windows does not store it.', 'Solo giochi di quegli store. La dimensione appare quando lo store la fornisce (Steam); negli altri resta vuota perch\u00E9 Windows non la salva.', 'Nur Spiele aus diesen Shops. Die Gr\u00F6\u00DFe erscheint, wenn der Shop sie meldet (Steam); sonst bleibt sie leer, weil Windows sie nicht speichert.', '\u0422\u043E\u043B\u044C\u043A\u043E \u0438\u0433\u0440\u044B \u0438\u0437 \u044D\u0442\u0438\u0445 \u043C\u0430\u0433\u0430\u0437\u0438\u043D\u043E\u0432. \u0420\u0430\u0437\u043C\u0435\u0440 \u043F\u043E\u043A\u0430\u0437\u044B\u0432\u0430\u0435\u0442\u0441\u044F, \u0435\u0441\u043B\u0438 \u043C\u0430\u0433\u0430\u0437\u0438\u043D \u0435\u0433\u043E \u0441\u043E\u043E\u0431\u0449\u0430\u0435\u0442 (Steam); \u0438\u043D\u0430\u0447\u0435 \u043F\u0443\u0441\u0442\u043E, \u043F\u043E\u0442\u043E\u043C\u0443 \u0447\u0442\u043E Windows \u0435\u0433\u043E \u043D\u0435 \u0445\u0440\u0430\u043D\u0438\u0442.', '\u4EC5\u8FD9\u4E9B\u5546\u5E97\u7684\u6E38\u620F\u3002\u4EC5\u5F53\u5546\u5E97\u63D0\u4F9B\u5927\u5C0F\u65F6\u624D\u663E\u793A\uFF08Steam\uFF09\uFF1B\u5176\u4ED6\u5546\u5E97\u4E3A\u7A7A\uFF0C\u56E0\u4E3A Windows \u4E0D\u4FDD\u5B58\u8BE5\u6570\u636E\u3002')
    'Sonidos' = @('Sounds', 'Suoni', 'T\u00F6ne', '\u0417\u0432\u0443\u043A\u0438', '\u58F0\u97F3')
    'Tamano' = @('Size', 'Dimensione', 'Gr\u00F6\u00DFe', '\u0420\u0430\u0437\u043C\u0435\u0440', '\u5927\u5C0F')
    'Calcular tamaños' = @('Sizes', 'Dimensioni', 'Gr\u00F6\u00DFen', '\u0420\u0430\u0437\u043C\u0435\u0440\u044B', '\u5927\u5C0F')
    'Tema' = @('Theme', 'Tema', 'Design', '\u0422\u0435\u043C\u0430', '\u4E3B\u9898')
    'Tiempo' = @('Time', 'Tempo', 'Zeit', '\u0412\u0440\u0435\u043C\u044F', '\u65F6\u957F')
    'Tienda' = @('Store', 'Store', 'Shop', '\u041C\u0430\u0433\u0430\u0437\u0438\u043D', '\u5546\u5E97')
    'Todavía no buscaste nada.' = @('Nothing searched yet.', 'Non hai ancora cercato.', 'Noch nichts gesucht.', '\u0412\u044B \u043F\u043E\u043A\u0430 \u043D\u0438\u0447\u0435\u0433\u043E \u043D\u0435 \u0438\u0441\u043A\u0430\u043B\u0438.', '\u8FD8\u6CA1\u6709\u67E5\u627E\u3002')
    'Todo lo instalado, con la RAM y el disco reales. Marque Borrar para desinstalar u Optimizar para cerrar y quitar del arranque.' = @('Everything installed, with real RAM and disk. Tick on the left to delete, on the right to optimize.', 'Tutto ci\u00F2 che \u00E8 installato, con RAM e disco reali. Spunta a sinistra per eliminare, a destra per ottimizzare.', 'Alles Installierte mit echtem RAM- und Speicherverbrauch. Links ankreuzen zum L\u00F6schen, rechts zum Optimieren.', '\u0412\u0441\u0451 \u0443\u0441\u0442\u0430\u043D\u043E\u0432\u043B\u0435\u043D\u043D\u043E\u0435, \u0441 \u0440\u0435\u0430\u043B\u044C\u043D\u043E\u0439 \u043F\u0430\u043C\u044F\u0442\u044C\u044E \u0438 \u0434\u0438\u0441\u043A\u043E\u043C. \u0421\u043B\u0435\u0432\u0430 \u2014 \u0443\u0434\u0430\u043B\u0438\u0442\u044C, \u0441\u043F\u0440\u0430\u0432\u0430 \u2014 \u043E\u043F\u0442\u0438\u043C\u0438\u0437\u0438\u0440\u043E\u0432\u0430\u0442\u044C.', '\u6240\u6709\u5DF2\u5B89\u88C5\u7684\u7A0B\u5E8F\uFF0C\u542B\u771F\u5B9E\u5185\u5B58\u4E0E\u78C1\u76D8\u5360\u7528\u3002\u5DE6\u4FA7\u52FE\u9009\u4E3A\u5220\u9664\uFF0C\u53F3\u4FA7\u4E3A\u4F18\u5316\u3002')
    'Todos los instalados' = @('All installed', 'Tutti installati', 'Alle installiert', '\u0412\u0441\u0435 \u0443\u0441\u0442\u0430\u043D\u043E\u0432\u043B\u0435\u043D\u043D\u044B\u0435', '\u5168\u90E8\u5DF2\u5B89\u88C5')
    'Todos los paquetes de driver de la tienda de Windows. Los repetidos aparecen marcados en rojo.' = @('Every driver package in the Windows store. Duplicates are marked in red.', 'Tutti i pacchetti driver dello store di Windows. I duplicati sono segnati in rosso.', 'Alle Treiberpakete im Windows-Speicher. Duplikate sind rot markiert.', '\u0412\u0441\u0435 \u043F\u0430\u043A\u0435\u0442\u044B \u0434\u0440\u0430\u0439\u0432\u0435\u0440\u043E\u0432 \u0432 \u0445\u0440\u0430\u043D\u0438\u043B\u0438\u0449\u0435 Windows. \u0414\u0443\u0431\u043B\u0438\u043A\u0430\u0442\u044B \u043E\u0442\u043C\u0435\u0447\u0435\u043D\u044B \u043A\u0440\u0430\u0441\u043D\u044B\u043C.', 'Windows \u9A71\u52A8\u5E93\u4E2D\u7684\u6240\u6709\u9A71\u52A8\u5305\u3002\u91CD\u590D\u9879\u6807\u7EA2\u663E\u793A\u3002')
    'Todos los tamaños ya estaban medidos.' = @('All sizes were already measured.', 'Tutte le dimensioni erano gi\u00E0 misurate.', 'Alle Gr\u00F6\u00DFen waren schon gemessen.', '\u0412\u0441\u0435 \u0440\u0430\u0437\u043C\u0435\u0440\u044B \u0443\u0436\u0435 \u0431\u044B\u043B\u0438 \u0438\u0437\u043C\u0435\u0440\u0435\u043D\u044B.', '\u6240\u6709\u5927\u5C0F\u90FD\u5DF2\u6D4B\u91CF\u3002')
    'Último uso' = @('Last used', 'Último uso', 'Zuletzt genutzt', '\u041F\u043E\u0441\u043B\u0435\u0434\u043D\u0438\u0439 \u0440\u0430\u0437', '\u4E0A\u6B21\u4F7F\u7528')
    'Un botón: revisa todos los drivers del equipo y te dice cuales tienen actualizacion en Windows Update.' = @('One button: checks every driver on the PC and tells you which ones have an update in Windows Update.', 'Un pulsante: controlla tutti i driver del PC e ti dice quali hanno un aggiornamento in Windows Update.', 'Ein Knopf: pr\u00FCft alle Treiber des PCs und zeigt, welche ein Update in Windows Update haben.', '\u041E\u0434\u043D\u0430 \u043A\u043D\u043E\u043F\u043A\u0430: \u043F\u0440\u043E\u0432\u0435\u0440\u044F\u0435\u0442 \u0432\u0441\u0435 \u0434\u0440\u0430\u0439\u0432\u0435\u0440\u044B \u043A\u043E\u043C\u043F\u044C\u044E\u0442\u0435\u0440\u0430 \u0438 \u043F\u043E\u043A\u0430\u0437\u044B\u0432\u0430\u0435\u0442, \u0434\u043B\u044F \u043A\u0430\u043A\u0438\u0445 \u0435\u0441\u0442\u044C \u043E\u0431\u043D\u043E\u0432\u043B\u0435\u043D\u0438\u0435 \u0432 Windows Update.', '\u4E00\u4E2A\u6309\u94AE\uFF1A\u68C0\u67E5\u7535\u8111\u4E0A\u7684\u6240\u6709\u9A71\u52A8\uFF0C\u5E76\u544A\u8BC9\u60A8\u54EA\u4E9B\u5728 Windows \u66F4\u65B0\u4E2D\u6709\u66F4\u65B0\u3002')
    'Una sola ventana para tener la PC al dia: revisa los drivers, limpia lo que sobra y libera memoria. Todo con datos reales de tu equipo, nada inventado.' = @('One window to keep your PC in shape: checks drivers, cleans what is left over and frees memory. All with real data from your machine, nothing made up.', 'Una sola finestra per tenere il PC in forma: controlla i driver, pulisce ci\u00F2 che avanza e libera memoria. Tutto con dati reali del tuo PC, niente inventato.', 'Ein Fenster, um den PC in Form zu halten: pr\u00FCft Treiber, r\u00E4umt \u00DCberfl\u00FCssiges auf und gibt Speicher frei. Alles mit echten Daten deines PCs, nichts erfunden.', '\u041E\u0434\u043D\u043E \u043E\u043A\u043D\u043E, \u0447\u0442\u043E\u0431\u044B \u0434\u0435\u0440\u0436\u0430\u0442\u044C \u041F\u041A \u0432 \u0444\u043E\u0440\u043C\u0435: \u043F\u0440\u043E\u0432\u0435\u0440\u044F\u0435\u0442 \u0434\u0440\u0430\u0439\u0432\u0435\u0440\u044B, \u0443\u0431\u0438\u0440\u0430\u0435\u0442 \u043B\u0438\u0448\u043D\u0435\u0435 \u0438 \u043E\u0441\u0432\u043E\u0431\u043E\u0436\u0434\u0430\u0435\u0442 \u043F\u0430\u043C\u044F\u0442\u044C. \u0412\u0441\u0451 \u043D\u0430 \u0440\u0435\u0430\u043B\u044C\u043D\u044B\u0445 \u0434\u0430\u043D\u043D\u044B\u0445 \u0432\u0430\u0448\u0435\u0433\u043E \u043A\u043E\u043C\u043F\u044C\u044E\u0442\u0435\u0440\u0430, \u0431\u0435\u0437 \u0432\u044B\u0434\u0443\u043C\u043E\u043A.', '\u4E00\u4E2A\u7A97\u53E3\u8BA9\u7535\u8111\u4FDD\u6301\u6700\u4F73\u72B6\u6001\uFF1A\u68C0\u67E5\u9A71\u52A8\u3001\u6E05\u7406\u591A\u4F59\u6587\u4EF6\u3001\u91CA\u653E\u5185\u5B58\u3002\u5168\u90E8\u4F7F\u7528\u7535\u8111\u7684\u771F\u5B9E\u6570\u636E\uFF0C\u7EDD\u4E0D\u865A\u6784\u3002')
    'Actualizaciones' = @('Actualizaciones', 'Aggiorna', 'Actualizaciones', '\u041E\u0431\u043D\u043E\u0432\u043B\u0435\u043D\u0438\u044F', '\u66F4\u65B0')
    'Veces' = @('Times', 'Volte', 'Anzahl', '\u0417\u0430\u043F\u0443\u0441\u043A\u0438', '\u6B21\u6570')
    'Version' = @('Version', 'Versione', 'Version', '\u0412\u0435\u0440\u0441\u0438\u044F', '\u7248\u672C')
    'Version de la app' = @('App version', 'Versione app', 'App-Version', '\u0412\u0435\u0440\u0441\u0438\u044F \u043F\u0440\u043E\u0433\u0440\u0430\u043C\u043C\u044B', '\u7A0B\u5E8F\u7248\u672C')
    'Volver a medir' = @('Measure again', 'Misura di nuovo', 'Neu messen', '\u0418\u0437\u043C\u0435\u0440\u0438\u0442\u044C \u0441\u043D\u043E\u0432\u0430', '\u91CD\u65B0\u6D4B\u91CF')
    'Windows Update no ofrece ninguna actualización de driver para este equipo: no hay nada para instalar.' = @('Windows Update offers no driver update for this PC: there is nothing to install.', 'Windows Update non offre aggiornamenti driver per questo PC: non c\u2019\u00E8 nulla da installare.', 'Windows Update bietet kein Treiber-Update f\u00FCr diesen PC: nichts zu installieren.', 'Windows Update \u043D\u0435 \u043F\u0440\u0435\u0434\u043B\u0430\u0433\u0430\u0435\u0442 \u043E\u0431\u043D\u043E\u0432\u043B\u0435\u043D\u0438\u0439 \u0434\u0440\u0430\u0439\u0432\u0435\u0440\u043E\u0432 \u0434\u043B\u044F \u044D\u0442\u043E\u0433\u043E \u041F\u041A: \u0443\u0441\u0442\u0430\u043D\u0430\u0432\u043B\u0438\u0432\u0430\u0442\u044C \u043D\u0435\u0447\u0435\u0433\u043E.', '\u6B64\u7535\u8111\u6CA1\u6709\u53EF\u7528\u7684\u9A71\u52A8\u66F4\u65B0\uFF1A\u65E0\u9700\u5B89\u88C5\u3002')
    'Windows Update solo ofrece los drivers que publica Microsoft: los de tarjeta de video (NVIDIA, AMD, Intel) casi nunca estan ahi, se bajan de la pagina del fabricante. Instalar necesita administrador y nada se instala sin que lo marques y confirmes.' = @('Windows Update only offers drivers published by Microsoft: graphics drivers (NVIDIA, AMD, Intel) are almost never there, you get them from the maker. Installing needs administrator and nothing installs unless you tick it and confirm.', 'Windows Update offre solo i driver pubblicati da Microsoft: quelli video (NVIDIA, AMD, Intel) quasi mai sono l\u00EC, si scaricano dal sito del produttore. Installare richiede amministratore e nulla si installa senza che tu lo selezioni e confermi.', 'Windows Update bietet nur von Microsoft ver\u00F6ffentlichte Treiber: Grafiktreiber (NVIDIA, AMD, Intel) sind fast nie dabei, die kommen vom Hersteller. Installieren braucht Administrator, und nichts wird installiert, ohne dass du es ankreuzt und best\u00E4tigst.', 'Windows Update \u043F\u0440\u0435\u0434\u043B\u0430\u0433\u0430\u0435\u0442 \u0442\u043E\u043B\u044C\u043A\u043E \u0434\u0440\u0430\u0439\u0432\u0435\u0440\u044B \u043E\u0442 Microsoft: \u0434\u0440\u0430\u0439\u0432\u0435\u0440\u044B \u0432\u0438\u0434\u0435\u043E\u043A\u0430\u0440\u0442 (NVIDIA, AMD, Intel) \u0442\u0430\u043C \u043F\u043E\u0447\u0442\u0438 \u043D\u0438\u043A\u043E\u0433\u0434\u0430 \u043D\u0435\u0442, \u0438\u0445 \u0431\u0435\u0440\u0443\u0442 \u0441 \u0441\u0430\u0439\u0442\u0430 \u043F\u0440\u043E\u0438\u0437\u0432\u043E\u0434\u0438\u0442\u0435\u043B\u044F. \u0414\u043B\u044F \u0443\u0441\u0442\u0430\u043D\u043E\u0432\u043A\u0438 \u043D\u0443\u0436\u0435\u043D \u0430\u0434\u043C\u0438\u043D\u0438\u0441\u0442\u0440\u0430\u0442\u043E\u0440, \u0438 \u043D\u0438\u0447\u0435\u0433\u043E \u043D\u0435 \u0443\u0441\u0442\u0430\u043D\u043E\u0432\u0438\u0442\u0441\u044F \u0431\u0435\u0437 \u0432\u0430\u0448\u0435\u0439 \u043E\u0442\u043C\u0435\u0442\u043A\u0438 \u0438 \u043F\u043E\u0434\u0442\u0432\u0435\u0440\u0436\u0434\u0435\u043D\u0438\u044F.', 'Windows \u66F4\u65B0\u53EA\u63D0\u4F9B\u5FAE\u8F6F\u53D1\u5E03\u7684\u9A71\u52A8\uFF1A\u663E\u5361\u9A71\u52A8\uFF08NVIDIA\u3001AMD\u3001Intel\uFF09\u51E0\u4E4E\u4E0D\u5728\u5176\u4E2D\uFF0C\u9700\u8981\u4ECE\u5382\u5546\u5B98\u7F51\u4E0B\u8F7D\u3002\u5B89\u88C5\u9700\u8981\u7BA1\u7406\u5458\u6743\u9650\uFF0C\u672A\u52FE\u9009\u5E76\u786E\u8BA4\u524D\u4E0D\u4F1A\u5B89\u88C5\u4EFB\u4F55\u5185\u5BB9\u3002')
    'El efecto es temporal: cada programa recupera memoria al usarse.' = @('Windows gives that RAM back to each app when you use it again: it is not permanent.', 'Windows restituisce quella RAM a ogni app quando la usi di nuovo: non \u00E8 permanente.', 'Windows gibt den Speicher jeder App zur\u00FCck, sobald du sie wieder nutzt: er ist nicht dauerhaft frei.', 'Windows \u0432\u0435\u0440\u043D\u0451\u0442 \u044D\u0442\u0443 \u043F\u0430\u043C\u044F\u0442\u044C \u043F\u0440\u043E\u0433\u0440\u0430\u043C\u043C\u0430\u043C, \u043A\u043E\u0433\u0434\u0430 \u0432\u044B \u0441\u043D\u043E\u0432\u0430 \u0438\u0445 \u043E\u0442\u043A\u0440\u043E\u0435\u0442\u0435: \u044D\u0442\u043E \u043D\u0435 \u043D\u0430\u0432\u0441\u0435\u0433\u0434\u0430.', '\u518D\u6B21\u4F7F\u7528\u7A0B\u5E8F\u65F6 Windows \u4F1A\u628A\u5185\u5B58\u8FD8\u7ED9\u5B83\u4EEC\uFF1A\u91CA\u653E\u5E76\u975E\u6C38\u4E45\u3002')
}

$script:TR['La versión de Marea instalada en este equipo.'] = @('The version of Marea you have installed.', 'La versione di Marea che hai installata.', 'Die installierte Version von Marea.', '\u0423\u0441\u0442\u0430\u043d\u043e\u0432\u043b\u0435\u043d\u043d\u0430\u044f \u0432\u0435\u0440\u0441\u0438\u044f Marea.', '\u5F53\u524D\u5B89\u88C5\u7684 Marea \u7248\u672C\u3002')
$script:TR['Instalado'] = @('Installed', 'Installato', 'Installiert', '\u0423\u0441\u0442\u0430\u043D\u043E\u0432\u043B\u0435\u043D', '\u5DF2\u5B89\u88C5')
$script:TR['En uso'] = @('In use', 'In uso', 'In Benutzung', '\u0418\u0441\u043F\u043E\u043B\u044C\u0437\u0443\u0435\u0442\u0441\u044F', '\u4F7F\u7528\u4E2D')
$script:TR['Repetido (en uso)'] = @('Duplicate (in use)', 'Duplicato (in uso)', 'Duplikat (in Benutzung)', '\u0414\u0443\u0431\u043B\u0438\u043A\u0430\u0442 (\u0438\u0441\u043F\u043E\u043B\u044C\u0437\u0443\u0435\u0442\u0441\u044F)', '\u91CD\u590D\uFF08\u4F7F\u7528\u4E2D\uFF09')
$script:TR['Repetido viejo'] = @('Old duplicate', 'Duplicato vecchio', 'Altes Duplikat', '\u0421\u0442\u0430\u0440\u044B\u0439 \u0434\u0443\u0431\u043B\u0438\u043A\u0430\u0442', '\u65E7\u91CD\u590D\u9879')
$script:TR['sistema'] = @('system', 'sistema', 'System', '\u0441\u0438\u0441\u0442\u0435\u043C\u043D\u043E\u0435', '\u7CFB\u7EDF')
$script:TR['sin tamano'] = @('no size', 'senza dimensione', 'ohne Gr\u00F6\u00DFe', '\u0431\u0435\u0437 \u0440\u0430\u0437\u043C\u0435\u0440\u0430', '\u65E0\u5927\u5C0F')
$script:TR['en uso ahora'] = @('in use now', 'in uso ora', 'jetzt in Benutzung', '\u0441\u0435\u0439\u0447\u0430\u0441 \u0438\u0441\u043F\u043E\u043B\u044C\u0437\u0443\u0435\u0442\u0441\u044F', '\u6B63\u5728\u4F7F\u7528')
$script:TR['sin datos de uso'] = @('no usage data', 'nessun dato di uso', 'keine Nutzungsdaten', '\u043D\u0435\u0442 \u0434\u0430\u043D\u043D\u044B\u0445 \u043E\u0431 \u0438\u0441\u043F\u043E\u043B\u044C\u0437\u043E\u0432\u0430\u043D\u0438\u0438', '\u65E0\u4F7F\u7528\u6570\u636E')
$script:TR['Listo: {0} dispositivos revisados. Windows Update no ofrece ninguna actualización de driver para este equipo.'] = @('Ready: {0} devices checked. Windows Update has no driver update for this PC.', 'Pronto: {0} dispositivi controllati. Windows Update non offre aggiornamenti driver per questo PC.', 'Fertig: {0} Ger\u00E4te gepr\u00FCft. Windows Update hat kein Treiber-Update f\u00FCr diesen PC.', '\u0413\u043E\u0442\u043E\u0432\u043E: \u043F\u0440\u043E\u0432\u0435\u0440\u0435\u043D\u043E \u0443\u0441\u0442\u0440\u043E\u0439\u0441\u0442\u0432: {0}. Windows Update \u043D\u0435 \u043F\u0440\u0435\u0434\u043B\u0430\u0433\u0430\u0435\u0442 \u043E\u0431\u043D\u043E\u0432\u043B\u0435\u043D\u0438\u0439 \u0434\u0440\u0430\u0439\u0432\u0435\u0440\u043E\u0432 \u0434\u043B\u044F \u044D\u0442\u043E\u0433\u043E \u041F\u041A.', '\u5B8C\u6210\uFF1A\u5DF2\u68C0\u67E5 {0} \u4E2A\u8BBE\u5907\u3002Windows \u66F4\u65B0\u6CA1\u6709\u9002\u7528\u4E8E\u6B64\u7535\u8111\u7684\u9A71\u52A8\u66F4\u65B0\u3002')
$script:TR['Listo: {0} dispositivos revisados y {1} con actualización disponible (marcados arriba). Marque los que desee y pulse Descargar e instalar.'] = @('Ready: {0} devices checked, {1} with an update (ticked above). Tick the ones you want and press Download and install.', 'Pronto: {0} dispositivi controllati, {1} con aggiornamento (selezionati sopra). Seleziona quelli che vuoi e premi Scarica e installa.', 'Fertig: {0} Ger\u00E4te gepr\u00FCft, {1} mit Update (oben angekreuzt). Kreuze die gew\u00FCnschten an und dr\u00FCcke Markierte laden und installieren.', '\u0413\u043E\u0442\u043E\u0432\u043E: \u043F\u0440\u043E\u0432\u0435\u0440\u0435\u043D\u043E \u0443\u0441\u0442\u0440\u043E\u0439\u0441\u0442\u0432: {0}, \u0441 \u043E\u0431\u043D\u043E\u0432\u043B\u0435\u043D\u0438\u0435\u043C: {1} (\u043E\u0442\u043C\u0435\u0447\u0435\u043D\u044B \u0432\u044B\u0448\u0435). \u041E\u0442\u043C\u0435\u0442\u044C\u0442\u0435 \u043D\u0443\u0436\u043D\u044B\u0435 \u0438 \u043D\u0430\u0436\u043C\u0438\u0442\u0435 \u00AB\u0421\u043A\u0430\u0447\u0430\u0442\u044C \u0438 \u0443\u0441\u0442\u0430\u043D\u043E\u0432\u0438\u0442\u044C\u00BB.', '\u5B8C\u6210\uFF1A\u5DF2\u68C0\u67E5 {0} \u4E2A\u8BBE\u5907\uFF0C\u5176\u4E2D {1} \u4E2A\u6709\u66F4\u65B0\uFF08\u5DF2\u5728\u4E0A\u65B9\u52FE\u9009\uFF09\u3002\u52FE\u9009\u9700\u8981\u7684\u9879\u5E76\u70B9\u51FB\u201C\u4E0B\u8F7D\u5E76\u5B89\u88C5\u201D\u3002')
$script:TR['Listo: {0} instalado(s)'] = @('Ready: {0} installed', 'Pronto: {0} installati', 'Fertig: {0} installiert', '\u0413\u043E\u0442\u043E\u0432\u043E: \u0443\u0441\u0442\u0430\u043D\u043E\u0432\u043B\u0435\u043D\u043E {0}', '\u5B8C\u6210\uFF1A\u5DF2\u5B89\u88C5 {0} \u9879')
$script:TR['Listo: se liberaron {0}.'] = @('Ready: {0} freed.', 'Pronto: liberati {0}.', 'Fertig: {0} freigegeben.', '\u0413\u043E\u0442\u043E\u0432\u043E: \u043E\u0441\u0432\u043E\u0431\u043E\u0436\u0434\u0435\u043D\u043E {0}.', '\u5B8C\u6210\uFF1A\u5DF2\u91CA\u653E {0}\u3002')
$script:TR['Se liberaron {0}. Windows le devuelve la RAM a cada app cuando la usas otra vez, asi que el numero se mueve con el tiempo.'] = @('{0} freed. Windows gives that RAM back to each app when you use it again, so the number moves over time.', 'Liberati {0}. Windows restituisce quella RAM a ogni app quando la riusi, quindi il numero cambia nel tempo.', '{0} freigegeben. Windows gibt den Speicher jeder App zur\u00FCck, sobald du sie wieder nutzt, die Zahl \u00E4ndert sich also mit der Zeit.', '\u041E\u0441\u0432\u043E\u0431\u043E\u0436\u0434\u0435\u043D\u043E {0}. Windows \u0432\u0435\u0440\u043D\u0451\u0442 \u044D\u0442\u0443 \u043F\u0430\u043C\u044F\u0442\u044C \u043F\u0440\u043E\u0433\u0440\u0430\u043C\u043C\u0430\u043C \u043F\u0440\u0438 \u0441\u043B\u0435\u0434\u0443\u044E\u0449\u0435\u043C \u0437\u0430\u043F\u0443\u0441\u043A\u0435, \u043F\u043E\u044D\u0442\u043E\u043C\u0443 \u0447\u0438\u0441\u043B\u043E \u043C\u0435\u043D\u044F\u0435\u0442\u0441\u044F.', '\u5DF2\u91CA\u653E {0}\u3002\u518D\u6B21\u4F7F\u7528\u7A0B\u5E8F\u65F6 Windows \u4F1A\u628A\u5185\u5B58\u8FD8\u7ED9\u5B83\u4EEC\uFF0C\u56E0\u6B64\u6570\u5B57\u4F1A\u53D8\u5316\u3002')
$script:TR['Listo: {0} paquete(s) borrados'] = @('Ready: {0} package(s) deleted', 'Pronto: {0} pacchetti eliminati', 'Fertig: {0} Paket(e) gel\u00F6scht', '\u0413\u043E\u0442\u043E\u0432\u043E: \u0443\u0434\u0430\u043B\u0435\u043D\u043E \u043F\u0430\u043A\u0435\u0442\u043E\u0432: {0}', '\u5B8C\u6210\uFF1A\u5DF2\u5220\u9664 {0} \u4E2A\u5305')
$script:TR['Listo: {0} apps que se pueden quitar{1}.'] = @('Ready: {0} apps you can remove{1}.', 'Pronto: {0} app che puoi rimuovere{1}.', 'Fertig: {0} Apps, die du entfernen kannst{1}.', '\u0413\u043E\u0442\u043E\u0432\u043E: \u043F\u0440\u043E\u0433\u0440\u0430\u043C\u043C, \u043A\u043E\u0442\u043E\u0440\u044B\u0435 \u043C\u043E\u0436\u043D\u043E \u0443\u0434\u0430\u043B\u0438\u0442\u044C: {0}{1}.', '\u5B8C\u6210\uFF1A\u53EF\u5220\u9664\u7684\u5E94\u7528 {0} \u4E2A{1}\u3002')
$script:TR[' ({0} ocultas del sistema)'] = @(' ({0} hidden system apps)', ' ({0} di sistema nascoste)', ' ({0} versteckte System-Apps)', ' (\u0441\u043A\u0440\u044B\u0442\u044B\u0445 \u0441\u0438\u0441\u0442\u0435\u043C\u043D\u044B\u0445: {0})', '\uFF08\u9690\u85CF\u7684\u7CFB\u7EDF\u5E94\u7528 {0} \u4E2A\uFF09')
$script:TR['Listo: medi {0} carpeta(s).'] = @('Ready: measured {0} folder(s).', 'Pronto: misurate {0} cartelle.', 'Fertig: {0} Ordner gemessen.', '\u0413\u043E\u0442\u043E\u0432\u043E: \u0438\u0437\u043C\u0435\u0440\u0435\u043D\u043E \u043F\u0430\u043F\u043E\u043A: {0}.', '\u5B8C\u6210\uFF1A\u5DF2\u6D4B\u91CF {0} \u4E2A\u6587\u4EF6\u5939\u3002')
$script:TR['Descargando e instalando {0} de {1}...'] = @('Downloading and installing {0} of {1}...', 'Scarico e installo {0} di {1}...', 'Lade und installiere {0} von {1}...', '\u0421\u043A\u0430\u0447\u0438\u0432\u0430\u043D\u0438\u0435 \u0438 \u0443\u0441\u0442\u0430\u043D\u043E\u0432\u043A\u0430 {0} \u0438\u0437 {1}...', '\u6B63\u5728\u4E0B\u8F7D\u5E76\u5B89\u88C5 {0}/{1}...')
$script:TR['No pude consultar Windows Update: {0}'] = @('Could not query Windows Update: {0}', 'Non ho potuto interrogare Windows Update: {0}', 'Windows Update konnte nicht abgefragt werden: {0}', '\u041D\u0435 \u0443\u0434\u0430\u043B\u043E\u0441\u044C \u043E\u0431\u0440\u0430\u0442\u0438\u0442\u044C\u0441\u044F \u043A Windows Update: {0}', '\u65E0\u6CD5\u67E5\u8BE2 Windows \u66F4\u65B0\uFF1A{0}')
$script:TR['No pude leer la tienda de drivers: {0}'] = @('Could not read the driver store: {0}', 'Non ho potuto leggere lo store dei driver: {0}', 'Treiber-Speicher konnte nicht gelesen werden: {0}', '\u041D\u0435 \u0443\u0434\u0430\u043B\u043E\u0441\u044C \u043F\u0440\u043E\u0447\u0438\u0442\u0430\u0442\u044C \u0445\u0440\u0430\u043D\u0438\u043B\u0438\u0449\u0435 \u0434\u0440\u0430\u0439\u0432\u0435\u0440\u043E\u0432: {0}', '\u65E0\u6CD5\u8BFB\u53D6\u9A71\u52A8\u5E93\uFF1A{0}')
$script:TR['Mayor uso'] = @('Most used', 'Pi\u00F9 usate', 'Meistgenutzt', '\u041F\u043E \u0438\u0441\u043F\u043E\u043B\u044C\u0437\u043E\u0432\u0430\u043D\u0438\u044E', '\u4F7F\u7528\u6700\u591A')
$script:TR['Mas RAM'] = @('Most RAM', 'Pi\u00F9 RAM', 'Meiste RAM', '\u041F\u043E \u043F\u0430\u043C\u044F\u0442\u0438', '\u5185\u5B58\u6700\u591A')
$script:TR['Mas disco'] = @('Most disk', 'Pi\u00F9 disco', 'Meister Speicher', '\u041F\u043E \u0434\u0438\u0441\u043A\u0443', '\u78C1\u76D8\u6700\u591A')
$script:TR['Nunca abierta'] = @('Never opened', 'Mai aperte', 'Nie ge\u00F6ffnet', '\u041D\u0435 \u043E\u0442\u043A\u0440\u044B\u0432\u0430\u043B\u0438\u0441\u044C', '\u4ECE\u672A\u6253\u5F00')
$script:TR['Sin usar hace 60 dias'] = @('Unused for 60 days', 'Non usate da 60 giorni', 'Seit 60 Tagen ungenutzt', '\u041D\u0435 \u0438\u0441\u043F\u043E\u043B\u044C\u0437\u043E\u0432\u0430\u043B\u0438\u0441\u044C 60 \u0434\u043D\u0435\u0439', '60 \u5929\u672A\u4F7F\u7528')
$script:TR['Nombre (A-Z)'] = @('Name (A-Z)', 'Nome (A-Z)', 'Name (A-Z)', '\u041F\u043E \u043D\u0430\u0437\u0432\u0430\u043D\u0438\u044E (\u0410-\u042F)', '\u540D\u79F0 (A-Z)')
$script:TR['Pescados: {0} de {1}'] = @('Fished: {0} of {1}', 'Pescati: {0} di {1}', 'Gefangen: {0} von {1}', '\u0412\u044B\u043B\u043E\u0432\u043B\u0435\u043D\u043E: {0} \u0438\u0437 {1}', '\u5DF2\u635E\u53D6\uFF1A{0}/{1}')
$script:TR['No se hizo nada.'] = @('Nothing was done.', 'Non \u00E8 stato fatto nulla.', 'Es wurde nichts gemacht.', '\u041D\u0438\u0447\u0435\u0433\u043E \u043D\u0435 \u0441\u0434\u0435\u043B\u0430\u043D\u043E.', '\u672A\u6267\u884C\u4EFB\u4F55\u64CD\u4F5C\u3002')
$script:TR['apps | uso real: '] = @('apps | real usage: ', 'app | uso reale: ', 'Apps | echte Nutzung: ', '\u043F\u0440\u043E\u0433\u0440\u0430\u043C\u043C | \u0440\u0435\u0430\u043B\u044C\u043D\u043E\u0435 \u0438\u0441\u043F\u043E\u043B\u044C\u0437\u043E\u0432\u0430\u043D\u0438\u0435: ', '\u5E94\u7528 | \u771F\u5B9E\u4F7F\u7528\uFF1A')
$script:TR[' | candidatas: '] = @(' | candidates: ', ' | candidate: ', ' | Kandidaten: ', ' | \u043A\u0430\u043D\u0434\u0438\u0434\u0430\u0442\u043E\u0432: ', ' | \u5019\u9009\uFF1A')
$script:TR[' | ocultas del sistema: '] = @(' | hidden system apps: ', ' | nascoste di sistema: ', ' | versteckte System-Apps: ', ' | \u0441\u043A\u0440\u044B\u0442\u044B\u0445 \u0441\u0438\u0441\u0442\u0435\u043C\u043D\u044B\u0445: ', ' | \u9690\u85CF\u7CFB\u7EDF\u5E94\u7528\uFF1A')
$script:TR['APAGADO'] = @('OFF', 'SPENTO', 'AUS', '\u0412\u042B\u041A\u041B', '\u5173')
$script:TR['PRENDIDO'] = @('ON', 'ACCESO', 'AN', '\u0412\u041A\u041B', '\u5F00')

function T {
    param([string]$s)
    if ([string]::IsNullOrEmpty($s)) { return $s }
    if ($script:Idioma -eq 'es') { return $s }
    if (-not $script:TR.ContainsKey($s)) { return $s }
    $v = $script:TR[$s]
    if ($null -eq $v) { return $s }
    $i = 0
    if ($script:IdxIdioma.ContainsKey($script:Idioma)) { $i = [int]$script:IdxIdioma[$script:Idioma] }
    return (U ([string]$v[$i]))
}

function TF {
    param([string]$s, $v0 = '', $v1 = '', $v2 = '')
    $t = T $s
    $t = $t.Replace('{0}', [string]$v0)
    $t = $t.Replace('{1}', [string]$v1)
    $t = $t.Replace('{2}', [string]$v2)
    return $t
}

function Cargar-Ajustes {
    $script:AltoFila = 42
    try {
        if (-not (Test-Path -LiteralPath $script:RutaAjustes)) { return }
        foreach ($linea in [System.IO.File]::ReadAllLines($script:RutaAjustes)) {
            if ([string]::IsNullOrWhiteSpace($linea)) { continue }
            $partes = $linea.Split('=')
            if ($partes.Count -lt 2) { continue }
            $k = $partes[0].Trim().ToLower()
            $v = $partes[1].Trim().ToLower()
            if ($k -eq 'idioma') {
                if (@('es','en','it','de','ru','zh') -contains $v) { $script:Idioma = $v }
            } elseif ($k -eq 'sonidos') { $script:Sonidos = ($v -eq '1') }
            elseif ($k -eq 'animaciones') { $script:Animaciones = ($v -eq '1') }
            elseif ($k -eq 'admin') { $script:AdminApp = ($v -eq '1') }
            elseif ($k -eq 'arranque') { $script:ArranqueApp = ($v -eq '1') }
            elseif ($k -eq 'ventana') { if (@('normal','grande','maximizada') -contains $v) { $script:VentanaApp = $v } }
            elseif ($k -eq 'pestana') { if (@('home','update','drivers','boost','tools','games') -contains $v) { $script:PestanaApp = $v } }
            elseif ($k -eq 'filas') { if (@('comodas','compactas') -contains $v) { $script:FilasApp = $v } }
            elseif ($k -eq 'refresco') { if (@('0','30','60','300') -contains $v) { $script:RefrescoApp = $v } }
            elseif ($k -eq 'aviso') { $script:AvisoApp = ($v -eq '1') }
        }
    } catch { }
    if ($script:FilasApp -eq 'compactas') { $script:AltoFila = 34 } else { $script:AltoFila = 42 }
}

function Guardar-Ajustes {
    try {
        if (-not (Test-Path -LiteralPath $script:RutaDatos)) { [void](New-Item -ItemType Directory -Path $script:RutaDatos -Force) }
        $lineas = New-Object System.Collections.ArrayList
        [void]$lineas.Add('idioma=' + $script:Idioma)
        if ($script:Sonidos) { [void]$lineas.Add('sonidos=1') } else { [void]$lineas.Add('sonidos=0') }
        if ($script:Animaciones) { [void]$lineas.Add('animaciones=1') } else { [void]$lineas.Add('animaciones=0') }
        if ($script:AdminApp) { [void]$lineas.Add('admin=1') } else { [void]$lineas.Add('admin=0') }
        if ($script:ArranqueApp) { [void]$lineas.Add('arranque=1') } else { [void]$lineas.Add('arranque=0') }
        [void]$lineas.Add('ventana=' + $script:VentanaApp)
        [void]$lineas.Add('pestana=' + $script:PestanaApp)
        [void]$lineas.Add('filas=' + $script:FilasApp)
        [void]$lineas.Add('refresco=' + $script:RefrescoApp)
        if ($script:AvisoApp) { [void]$lineas.Add('aviso=1') } else { [void]$lineas.Add('aviso=0') }
        [System.IO.File]::WriteAllLines($script:RutaAjustes, [string[]]$lineas.ToArray())
    } catch { }
}

function Set-ArranqueApp {
    param([bool]$Activo)
    try {
        $clave = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
        if (-not (Test-Path -LiteralPath $clave)) { return }
        if ($Activo) {
            $vbs = ''
            try { $vbs = Join-Path $script:CarpetaApp 'Marea.vbs' } catch { $vbs = '' }
            if ($script:SoyExe) { $vbs = [string]$script:RutaPs1 }
            if ($script:Lanzador -ne '') { $vbs = $script:Lanzador }
            if ([string]::IsNullOrWhiteSpace($vbs)) { return }
            Set-ItemProperty -LiteralPath $clave -Name 'MareaApp' -Value ('"' + $vbs + '"') -ErrorAction Stop
        } else {
            Remove-ItemProperty -LiteralPath $clave -Name 'MareaApp' -ErrorAction SilentlyContinue
        }
    } catch { }
}

function Play-Sonido {
    if (-not $script:Sonidos) { return }
    try { [System.Media.SystemSounds]::Asterisk.Play() } catch { }
}

function FuenteUI {
    param([double]$Tam, $Estilo = $null)
    $fam = 'Segoe UI'
    if ($script:Idioma -eq 'zh') { $fam = 'Microsoft YaHei UI' }
    if ($null -eq $Estilo) { return (New-Object System.Drawing.Font($fam, $Tam)) }
    return (New-Object System.Drawing.Font($fam, $Tam, $Estilo))
}

Cargar-Ajustes


# ---------------------------------------------------------------------
#  Una muestra: procesos con ventana visible, una linea por proceso.
# ---------------------------------------------------------------------
function Invoke-RegistrarUso {
    try {
        if (-not (Test-Path -LiteralPath $script:RutaDatos)) {
            [void](New-Item -ItemType Directory -Path $script:RutaDatos -Force -ErrorAction Stop)
        }
    } catch {
        return
    }
    $sello = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    $lineas = New-Object 'System.Collections.Generic.List[string]'
    $procs = @()
    try { $procs = @(Get-Process -ErrorAction SilentlyContinue) } catch { $procs = @() }
    foreach ($p in $procs) {
        if ($null -eq $p) { continue }
        $ventana = [long]0
        try { $ventana = [long]$p.MainWindowHandle } catch { $ventana = 0 }
        if ($ventana -eq 0) { continue }
        $nom = ''
        try { $nom = ([string]$p.ProcessName).ToLower() } catch { $nom = '' }
        if ($nom -eq '') { continue }
        $lineas.Add($sello + ';' + [string]$p.Id + ';' + $nom)
    }
    if ($lineas.Count -eq 0) { return }
    try { [IO.File]::AppendAllLines($script:RutaUso, $lineas) } catch { }
    try {
        $fi = Get-Item -LiteralPath $script:RutaUso -ErrorAction Stop
        if ($fi.Length -gt 1500000) {
            $todas = @([IO.File]::ReadAllLines($script:RutaUso))
            $n = $todas.Count
            if ($n -gt 40000) {
                $recorte = $todas[($n - 40000)..($n - 1)]
                [IO.File]::WriteAllLines($script:RutaUso, [string[]]$recorte)
            }
        }
    } catch { }
}

# ---------------------------------------------------------------------
#  Modo registrador: lo llama la tarea programada, no abre ventana.
# ---------------------------------------------------------------------
if ($Registrar) {
    try { Invoke-RegistrarUso } catch { }
    if ($Bucle) {
        while ($true) {
            $vuelta = 0
            while ($vuelta -lt 30) {
                if (Test-Path -LiteralPath $script:RutaParar) { break }
                Start-Sleep -Seconds 10
                $vuelta = $vuelta + 1
            }
            if (Test-Path -LiteralPath $script:RutaParar) { break }
            try { Invoke-RegistrarUso } catch { }
        }
    }
    exit
}

# ---------------------------------------------------------------------
#  La app siempre corre como administrador.
# ---------------------------------------------------------------------
if (-not $Registrar -and $script:AdminApp) {
    $yaAdmin = $false
    try {
        $identidad = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($identidad)
        $yaAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        $yaAdmin = $false
    }
    if (-not $yaAdmin) {
        $relanzo = $false
        try {
            if ($script:SoyExe) {
                Start-Process -FilePath ([string]$script:RutaPs1) -Verb RunAs -ErrorAction Stop
            } else {
                $argumentos = '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + [string]$script:RutaPs1 + '"'
                Start-Process -FilePath 'powershell.exe' -ArgumentList $argumentos -Verb RunAs -ErrorAction Stop
            }
            $relanzo = $true
        } catch {
            $relanzo = $false
        }
        if (-not $relanzo) {
            try {
                Add-Type -AssemblyName System.Windows.Forms
                $texto = 'Marea necesita permiso de administrador para limpiar la cache del sistema, liberar memoria e instalar drivers.' + [char]13 + [char]10 + [char]13 + [char]10 + 'Se canceló el aviso de Windows, por lo que la aplicación se cerrará. Si queres usarla, abrila otra vez y acepta el permiso.'
                [void][System.Windows.Forms.MessageBox]::Show($texto, 'Marea', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            } catch { }
        }
        exit
    }
}

# ---------------------------------------------------------------------
#  Lee el archivo y calcula por app: aperturas, minutos y ultima vez.
# ---------------------------------------------------------------------
function Get-UsoRegistrado {
    $res = @{}
    $script:UsoDesde = ''
    if (-not (Test-Path -LiteralPath $script:RutaUso)) { return $res }
    $lineas = @()
    try { $lineas = @([IO.File]::ReadAllLines($script:RutaUso)) } catch { return $res }
    $porApp = @{}
    $primera = $null
    foreach ($l in $lineas) {
        if ([string]::IsNullOrWhiteSpace($l)) { continue }
        $p = $l.Split(';')
        if ($p.Length -lt 3) { continue }
        $dt = [DateTime]::MinValue
        $ok = $true
        try { $dt = [DateTime]::ParseExact($p[0].Trim(), 'yyyy-MM-dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture) } catch { $ok = $false }
        if (-not $ok) { continue }
        $pidv = 0
        try { $pidv = [int]$p[1] } catch { $pidv = 0 }
        $nom = $p[2].Trim().ToLower()
        if ($nom -eq '') { continue }
        if ($null -eq $primera) { $primera = $dt }
        if (-not $porApp.ContainsKey($nom)) { $porApp[$nom] = New-Object System.Collections.ArrayList }
        [void]$porApp[$nom].Add((New-Object psobject -Property @{ T = $dt; Pid = $pidv }))
    }
    if ($null -ne $primera) { $script:UsoDesde = $primera.ToString('yyyy-MM-dd HH:mm') }
    foreach ($k in @($porApp.Keys)) {
        $m = @($porApp[$k] | Sort-Object -Property T)
        if ($m.Count -eq 0) { continue }
        $veces = 0
        $min = [double]0
        $prev = $null
        foreach ($s in $m) {
            if ($null -eq $prev) {
                $veces = 1
            } else {
                $dif = ($s.T - $prev.T).TotalMinutes
                if ($s.Pid -eq $prev.Pid) {
                    if ($dif -gt 6) { $veces = $veces + 1 }
                    elseif ($dif -gt 0) { $min = $min + [Math]::Min($dif, 5) }
                } else {
                    $veces = $veces + 1
                }
            }
            $prev = $s
        }
        $res[$k] = New-Object psobject -Property @{
            Veces = [long]$veces
            Minutos = [long][Math]::Round($min)
            Ultima = $m[$m.Count - 1].T
        }
    }
    return $res
}

function Format-Tiempo {
    param([long]$Minutos)
    if ($Minutos -lt 1) { return '' }
    if ($Minutos -lt 60) { return ([string]$Minutos + ' min') }
    $h = [int][Math]::Floor($Minutos / 60)
    $m = [int]($Minutos % 60)
    if ($m -eq 0) { return ([string]$h + ' h') }
    return ([string]$h + ' h ' + [string]$m + ' min')
}

# ---------------------------------------------------------------------
#  Busca en el registro propio la entrada que corresponde a una app.
# ---------------------------------------------------------------------
function Get-UsoDeApp {
    param($App, $Tabla)
    if ($null -eq $Tabla) { return $null }
    if ($Tabla.Count -eq 0) { return $null }
    $exe = ([string]$App.Exe).ToLower()
    if ($exe -ne '' -and $Tabla.ContainsKey($exe)) { return $Tabla[$exe] }
    $nom = ([string]$App.Nombre).ToLower()
    $plano = $nom -replace '[^a-z0-9]', ''
    foreach ($k in @($Tabla.Keys)) {
        $kp = $k -replace '[^a-z0-9]', ''
        if ($kp -ne '' -and $kp -eq $plano) { return $Tabla[$k] }
    }
    foreach ($k in @($Tabla.Keys)) {
        if ($k.Length -ge 5 -and $nom.Contains($k)) { return $Tabla[$k] }
    }
    foreach ($k in @($Tabla.Keys)) {
        $kp = $k -replace '[^a-z0-9]', ''
        if ($kp.Length -ge 5 -and $plano.Contains($kp)) { return $Tabla[$k] }
    }
    return $null
}

# ---------------------------------------------------------------------
#  Estado del registro: tarea programada o arranque automatico.
# ---------------------------------------------------------------------
function Get-EstadoRegistro {
    $r = New-Object psobject -Property @{ Activo = $false; Como = '' }
    try {
        $t = Get-ScheduledTask -TaskName $script:TareaUso -ErrorAction Stop
        if ($null -ne $t) {
            $r.Activo = $true
            $r.Como = 'tarea programada'
        }
    } catch { }
    if (-not $r.Activo) {
        try {
            $item = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -ErrorAction Stop
            if ($null -ne $item) {
                foreach ($n in @($item.PSObject.Properties.Name)) {
                    if ($n -eq 'MareaUso') { $r.Activo = $true; $r.Como = 'arranque automatico' }
                }
            }
        } catch { }
    }
    return $r
}

# ---------------------------------------------------------------------
#  Activa el registro cada 5 minutos. Sin permisos de administrador.
# ---------------------------------------------------------------------
function Start-Registro {
    try {
        if (-not (Test-Path -LiteralPath $script:RutaDatos)) {
            [void](New-Item -ItemType Directory -Path $script:RutaDatos -Force -ErrorAction Stop)
        }
    } catch {
        return 'No pude crear la carpeta de datos.'
    }
    try {
        if (Test-Path -LiteralPath $script:RutaParar) {
            Remove-Item -LiteralPath $script:RutaParar -Force -ErrorAction SilentlyContinue
        }
    } catch { }
    try { Invoke-RegistrarUso } catch { }

    $rutaApp = [string]$script:RutaPs1
    if ([string]::IsNullOrWhiteSpace($rutaApp) -or -not (Test-Path -LiteralPath $rutaApp)) { return 'No pude ubicar el archivo del programa.' }

    $exe = 'powershell.exe'
    try { $exe = (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') } catch { $exe = 'powershell.exe' }

    $argumento = '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $rutaApp + '" -Registrar'

    $listo = $false
    try {
        $accion = New-ScheduledTaskAction -Execute $exe -Argument $argumento
        $disparo = New-ScheduledTaskTrigger -Once -At ((Get-Date).AddMinutes(1)) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration ([TimeSpan]::MaxValue)
        $conf = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew
        Register-ScheduledTask -TaskName $script:TareaUso -Action $accion -Trigger $disparo -Settings $conf -Description 'Optimizador de PC: anota cada 5 minutos que apps tienen ventana abierta.' -Force -ErrorAction Stop | Out-Null
        $listo = $true
    } catch {
        $listo = $false
    }
    if ($listo) { return 'Registro activado: tarea programada cada 5 minutos.' }

    $valor = '"' + $exe + '" -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $rutaApp + '" -Registrar -Bucle'
    $lineaInicio = '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $rutaApp + '" -Registrar -Bucle'
    try {
        $run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
        if (-not (Test-Path -LiteralPath $run)) {
            [void](New-Item -Path $run -Force -ErrorAction Stop)
        }
        Set-ItemProperty -LiteralPath $run -Name 'MareaUso' -Value $valor -ErrorAction Stop
        try { Start-Process -FilePath $exe -ArgumentList $lineaInicio -WindowStyle Hidden -ErrorAction SilentlyContinue } catch { }
        return 'Registro activado con el plan B (arranque automatico): queda midiendo ahora y en cada inicio de sesion.'
    } catch {
        return ('No pude activar el registro: ' + $_.Exception.Message)
    }
}

# ---------------------------------------------------------------------
#  Detiene el registro y deja lo medido.
# ---------------------------------------------------------------------
function Stop-Registro {
    $hecho = $false
    try {
        $t = Get-ScheduledTask -TaskName $script:TareaUso -ErrorAction Stop
        if ($null -ne $t) {
            Unregister-ScheduledTask -TaskName $script:TareaUso -Confirm:$false -ErrorAction Stop
            $hecho = $true
        }
    } catch { }
    try {
        $run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
        if (Test-Path -LiteralPath $run) {
            $item = Get-Item -LiteralPath $run -ErrorAction SilentlyContinue
            if ($null -ne $item) {
                foreach ($n in @($item.GetValueNames())) {
                    if ($n -eq 'MareaUso') {
                        Remove-ItemProperty -LiteralPath $run -Name 'MareaUso' -ErrorAction Stop
                        $hecho = $true
                    }
                }
            }
        }
    } catch { }
    try {
        if (-not (Test-Path -LiteralPath $script:RutaDatos)) {
            [void](New-Item -ItemType Directory -Path $script:RutaDatos -Force -ErrorAction Stop)
        }
        [IO.File]::WriteAllText($script:RutaParar, 'parar')
        $hecho = $true
    } catch { }
    if ($hecho) { return 'Registro detenido. Lo medido hasta ahora queda guardado.' }
    return 'No encontre un registro activo.'
}

# ---------------------------------------------------------------------
#  Chequeo de la PC: solo lectura, todo con "no disponible" si falla.
# ---------------------------------------------------------------------
function Invoke-Chequeo {
    $l = New-Object System.Collections.ArrayList
    $res = New-Object System.Collections.ArrayList
    $nd = 'no disponible'
    [void]$l.Add('CHEQUEO DE LA PC - ' + (Get-Date).ToString('yyyy-MM-dd HH:mm'))
    [void]$l.Add('')

    [void]$l.Add('--- DISCOS ---')
    $lineaDisco = ''
    try {
        $discos = @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop)
        if ($discos.Count -eq 0) { [void]$l.Add('  ' + $nd) }
        foreach ($d in $discos) {
            $tot = [double]$d.Size / 1GB
            $lib = [double]$d.FreeSpace / 1GB
            $pct = 0
            if ($d.Size -gt 0) { $pct = [int][Math]::Round((($d.Size - $d.FreeSpace) / $d.Size) * 100) }
            [void]$l.Add(('  {0}  {1:N0} GB libres de {2:N0} GB  ({3}% usado)' -f $d.DeviceID, $lib, $tot, $pct))
            if ($lineaDisco -eq '') { $lineaDisco = ('Disco {0}: {1}% usado, {2:N0} GB libres' -f $d.DeviceID, $pct, $lib) }
        }
    } catch {
        [void]$l.Add('  ' + $nd)
    }

    [void]$l.Add('--- SALUD DEL DISCO ---')
    $algo = $false
    try {
        $pd = @(Get-PhysicalDisk -ErrorAction Stop)
        foreach ($p in $pd) {
            $tipo = ''
            try { $tipo = [string]$p.MediaType } catch { $tipo = '' }
            [void]$l.Add(('  {0}: estado {1}, tipo {2}, {3:N0} GB' -f $p.FriendlyName, $p.HealthStatus, $tipo, ([double]$p.Size / 1GB)))
            $algo = $true
        }
    } catch { }
    if (-not $algo) { [void]$l.Add('  ' + $nd) }
    try {
        $rel = @(Get-PhysicalDisk -ErrorAction Stop | Get-StorageReliabilityCounter -ErrorAction Stop)
        $puesto = $false
        foreach ($r in $rel) {
            if ($null -ne $r.Wear -and [string]$r.Wear -ne '') {
                [void]$l.Add('  Desgaste estimado: ' + [string]$r.Wear + '%')
                $puesto = $true
            }
        }
        if (-not $puesto) { [void]$l.Add('  Desgaste: ' + $nd) }
    } catch {
        [void]$l.Add('  Desgaste: ' + $nd)
    }

    [void]$l.Add('--- MEMORIA ---')
    $lineaRam = ''
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $totGb = [double]$os.TotalVisibleMemorySize / 1MB
        $libGb = [double]$os.FreePhysicalMemory / 1MB
        $usoGb = $totGb - $libGb
        $pct = 0
        if ($totGb -gt 0) { $pct = [int][Math]::Round(($usoGb / $totGb) * 100) }
        [void]$l.Add(('  {0:N1} GB en total, {1:N1} GB en uso, {2:N1} GB libres ({3}%)' -f $totGb, $usoGb, $libGb, $pct))
        $lineaRam = ('RAM: {0}% en uso ({1:N1} de {2:N1} GB)' -f $pct, $usoGb, $totGb)
    } catch {
        [void]$l.Add('  ' + $nd)
    }
    try {
        $mods = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction Stop)
        if ($mods.Count -gt 0) {
            $ranuras = 0
            try {
                $arr = @(Get-CimInstance -ClassName Win32_PhysicalMemoryArray -ErrorAction Stop)
                if ($arr.Count -gt 0) { $ranuras = [int]$arr[0].MemoryDevices }
            } catch { $ranuras = 0 }
            $txt = ('  {0} modulo(s) de {1:N0} GB a {2} MT/s' -f $mods.Count, ([double]$mods[0].Capacity / 1GB), [int]$mods[0].Speed)
            if ($ranuras -gt 0) { $txt = $txt + ('  ({0} de {1} ranuras ocupadas)' -f $mods.Count, $ranuras) }
            [void]$l.Add($txt)
        } else {
            [void]$l.Add('  Modulos: ' + $nd)
        }
    } catch {
        [void]$l.Add('  Modulos: ' + $nd)
    }

    [void]$l.Add('--- PROCESADOR ---')
    try {
        $cpu = @(Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop)
        if ($cpu.Count -gt 0) {
            [void]$l.Add('  ' + ([string]$cpu[0].Name).Trim())
            [void]$l.Add(('  {0} nucleos, {1} hilos, uso ahora {2}%' -f $cpu[0].NumberOfCores, $cpu[0].NumberOfLogicalProcessors, $cpu[0].LoadPercentage))
        } else {
            [void]$l.Add('  ' + $nd)
        }
    } catch {
        [void]$l.Add('  ' + $nd)
    }

    [void]$l.Add('--- TEMPERATURAS ---')
    $tOk = $false
    try {
        $zonas = @(Get-CimInstance -Namespace 'root/WMI' -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop)
        foreach ($z in $zonas) {
            $c = ([double]$z.CurrentTemperature / 10.0) - 273.15
            if ($c -gt -40 -and $c -lt 200) {
                [void]$l.Add(('  {0}: {1:N0} C' -f ([string]$z.InstanceName), $c))
                $tOk = $true
            }
        }
    } catch { }
    if (-not $tOk) { [void]$l.Add('  Windows no entrega las temperaturas en este equipo (' + $nd + ')') }

    [void]$l.Add('--- ENCENDIDO ---')
    $lineaArranque = ''
    try {
        $os2 = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $t = (Get-Date) - $os2.LastBootUpTime
        [void]$l.Add(('  Arrancado hace {0} dia(s) y {1} hora(s), ultimo arranque {2}' -f [int]$t.Days, [int]$t.Hours, $os2.LastBootUpTime.ToString('yyyy-MM-dd HH:mm')))
        $lineaArranque = ('Arrancado hace {0} dia(s) y {1} hora(s)' -f [int]$t.Days, [int]$t.Hours)
    } catch {
        [void]$l.Add('  ' + $nd)
    }

    [void]$l.Add('--- APPS DE INICIO ---')
    try {
        $ini = @(Get-CimInstance -ClassName Win32_StartupCommand -ErrorAction Stop)
        if ($ini.Count -eq 0) {
            [void]$l.Add('  Ninguna')
        } else {
            foreach ($i in $ini) { [void]$l.Add(('  {0}   ({1})' -f [string]$i.Name, [string]$i.Location)) }
            [void]$l.Add('  Impacto: Windows no lo expone por API, se ve en el Administrador de tareas.')
        }
    } catch {
        [void]$l.Add('  ' + $nd)
    }

    [void]$l.Add('--- ACTUALIZACIONES ---')
    try {
        $qfe = @(Get-CimInstance -ClassName Win32_QuickFixEngineering -ErrorAction Stop)
        if ($qfe.Count -gt 0) {
            $ult = $qfe | Sort-Object -Property InstalledOn -Descending | Select-Object -First 1
            [void]$l.Add('  Última actualización instalada: ' + [string]$ult.HotFixID + ' el ' + [string]$ult.InstalledOn)
        } else {
            [void]$l.Add('  Sin registro de parches')
        }
        [void]$l.Add('  Pendientes: no se pueden leer sin permisos de administrador.')
    } catch {
        [void]$l.Add('  ' + $nd)
    }

    [void]$l.Add('--- TOP 5 POR RAM AHORA ---')
    try {
        $top = @(Get-Process -ErrorAction SilentlyContinue | Sort-Object -Property WorkingSet64 -Descending | Select-Object -First 5)
        foreach ($p in $top) {
            [void]$l.Add(('  {0}   {1}' -f [string]$p.ProcessName, (Format-Tamano ([long]$p.WorkingSet64))))
        }
    } catch {
        [void]$l.Add('  ' + $nd)
    }

    [void]$l.Add('--- DEFENDER ---')
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        $estado = 'apagado'
        if ($mp.AntivirusEnabled) { $estado = 'activo' }
        [void]$l.Add('  Antivirus: ' + $estado)
        if ($null -ne $mp.AntivirusSignatureLastUpdated) {
            [void]$l.Add('  Firmas: ' + $mp.AntivirusSignatureLastUpdated.ToString('yyyy-MM-dd HH:mm'))
        } else {
            [void]$l.Add('  Firmas: ' + $nd)
        }
    } catch {
        [void]$l.Add('  ' + $nd)
    }

    if ($lineaDisco -ne '') { [void]$res.Add($lineaDisco) }
    if ($lineaRam -ne '') { [void]$res.Add($lineaRam) }
    if ($lineaArranque -ne '') { [void]$res.Add($lineaArranque) }
    $script:ResumenChequeo = ($res -join "`r`n")
    return @($l)
}

$script:Apps = @()
$script:UAEntradas = 0
$script:Ocultas = 0
$script:UADump = ''

# ---------------------------------------------------------------------
#  Texto ROT13 (los nombres de UserAssist vienen cifrados asi)
# ---------------------------------------------------------------------
function ConvertFrom-Rot13 {
    param([string]$Texto)
    if ([string]::IsNullOrEmpty($Texto)) { return '' }
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $Texto.ToCharArray()) {
        $n = [int]$ch
        if ($n -ge 65 -and $n -le 90) { $n = (($n - 65 + 13) % 26) + 65 }
        elseif ($n -ge 97 -and $n -le 122) { $n = (($n - 97 + 13) % 26) + 97 }
        [void]$sb.Append([char]$n)
    }
    return $sb.ToString()
}

# ---------------------------------------------------------------------
#  FILETIME (8 bytes) a fecha local. Devuelve $null si el dato no sirve.
# ---------------------------------------------------------------------
function Get-FechaDeBytes {
    param([byte[]]$Bytes, [int]$Offset)
    if ($null -eq $Bytes) { return $null }
    if ($Bytes.Length -lt ($Offset + 8)) { return $null }
    $v = [BitConverter]::ToInt64($Bytes, $Offset)
    if ($v -le 0) { return $null }
    try {
        $d = [DateTime]::FromFileTime($v)
        if ($d.Year -lt 2000) { return $null }
        if ($d -gt (Get-Date).AddDays(1)) { return $null }
        return $d
    } catch {
        return $null
    }
}

# ---------------------------------------------------------------------
#  Lee UserAssist: cuantas veces se abrio cada cosa y cuando fue la
#  ultima vez. Va por .NET directo al registro para no depender del
#  proveedor de PowerShell. Si no hay dato la lista viene vacia.
# ---------------------------------------------------------------------
function Get-UserAssist {
    $lista = New-Object System.Collections.ArrayList
    $script:UAEntradas = 0
    $script:UADump = ''
    $base = $null
    try {
        $base = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Microsoft\Windows\CurrentVersion\Explorer\UserAssist')
    } catch {
        $base = $null
    }
    if ($null -eq $base) { return $lista }

    $guias = @()
    try { $guias = @($base.GetSubKeyNames()) } catch { $guias = @() }
    foreach ($g in $guias) {
        $cuenta = $null
        try { $cuenta = $base.OpenSubKey($g + '\Count') } catch { $cuenta = $null }
        if ($null -eq $cuenta) { continue }
        $nombres = @()
        try { $nombres = @($cuenta.GetValueNames()) } catch { $nombres = @() }
        foreach ($nom in $nombres) {
            if ([string]::IsNullOrEmpty($nom)) { continue }
            $datos = $null
            try {
                $datos = $cuenta.GetValue($nom, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            } catch {
                $datos = $null
            }
            if ($null -eq $datos) { continue }
            if (-not ($datos -is [byte[]])) { continue }
            if ($datos.Length -lt 68) { continue }
            $veces = 0
            try { $veces = [BitConverter]::ToInt32($datos, 4) } catch { $veces = 0 }
            $ultima = Get-FechaDeBytes -Bytes $datos -Offset 60
            $clave = ''
            try { $clave = (ConvertFrom-Rot13 $nom).ToLower() } catch { $clave = '' }
            if ($clave -eq '') { continue }
            $o = New-Object psobject -Property @{ Clave = $clave; Veces = $veces; Ultima = $ultima }
            [void]$lista.Add($o)
            $script:UAEntradas = $script:UAEntradas + 1
        }
        try { $cuenta.Close() } catch { }
    }
    try { $base.Close() } catch { }

    # copia en texto plano para poder revisar si algo no cuadra
    try {
        $lineas = New-Object 'System.Collections.Generic.List[string]'
        $lineas.Add('veces' + [char]9 + 'ultima' + [char]9 + 'clave')
        foreach ($u in $lista) {
            $f = ''
            if ($null -ne $u.Ultima) { $f = $u.Ultima.ToString('yyyy-MM-dd HH:mm') }
            $lineas.Add(([string]$u.Veces) + [char]9 + $f + [char]9 + $u.Clave)
        }
        $rutaDump = Join-Path $env:TEMP 'optimizador-uso.txt'
        [IO.File]::WriteAllLines($rutaDump, $lineas)
        $script:UADump = $rutaDump
    } catch {
        $script:UADump = ''
    }
    return $lista
}

# ---------------------------------------------------------------------
#  Carpeta de instalacion, solo si es util para asociar procesos.
#  Devuelve '' para carpetas demasiado generales (C:\Program Files...)
# ---------------------------------------------------------------------
$script:ExeGenericos = '^(update|updater|setup|install|installer|uninstall|uninst|unins\d*|launcher|helper|msiexec|rundll32|cmd|powershell|wscript|cscript|explorer|javaw?|pythonw?|node)$'

function Get-CarpetaSegura {
    param([string]$Ruta)
    if ([string]::IsNullOrWhiteSpace($Ruta)) { return '' }
    $r = $Ruta.Trim().Trim('"')
    if ($r -eq '') { return '' }
    try {
        if (-not (Test-Path -LiteralPath $r -PathType Container)) { return '' }
        $rp = Resolve-Path -LiteralPath $r -ErrorAction Stop
        $t = $rp.ProviderPath.ToLower().TrimEnd('\')
    } catch {
        return ''
    }
    if ($t.Length -lt 12) { return '' }
    $genericas = @('c:\program files', 'c:\program files (x86)', 'c:\windows', 'c:\programdata', 'c:\users', 'c:\program files\windowsapps', 'c:\program files\common files')
    if ($genericas -contains $t) { return '' }
    if ($t -match '^[a-z]:\\(program files( \(x86\))?|programdata|users|windows)$') { return '' }
    if ($t -match '^[a-z]:\\users\\[^\\]+(\\(desktop|documents|downloads|appdata(\\(local|locallow|roaming)(\\(programs|temp))?)?))?$') { return '' }
    return ($t + '\')
}

# ---------------------------------------------------------------------
#  Saca la ruta del .exe desde DisplayIcon. Devuelve '' si no hay.
# ---------------------------------------------------------------------
function Get-RutaDeIcono {
    param([string]$Icono)
    if ([string]::IsNullOrWhiteSpace($Icono)) { return '' }
    $i = $Icono.Trim()
    if ($i.StartsWith('@')) { $i = $i.Substring(1) }
    if ($i.StartsWith('"')) {
        $fin = $i.IndexOf('"', 1)
        if ($fin -gt 1) { $i = $i.Substring(1, $fin - 1) }
    } else {
        $c = $i.IndexOf(',')
        if ($c -gt 0) { $i = $i.Substring(0, $c) }
    }
    $i = $i.Trim()
    if ($i -notmatch '(?i)\.exe$') { return '' }
    return $i
}

# ---------------------------------------------------------------------
#  Separa un comando ("C:\algo\uninst.exe" /S) en programa y argumentos.
# ---------------------------------------------------------------------
function Split-Comando {
    param([string]$Comando)
    $r = New-Object psobject -Property @{ Exe = ''; ArgLinea = '' }
    if ([string]::IsNullOrWhiteSpace($Comando)) { return $r }
    $c = $Comando.Trim()
    if ($c.StartsWith('"')) {
        $fin = $c.IndexOf('"', 1)
        if ($fin -lt 0) { $r.Exe = $c.Trim('"'); return $r }
        $r.Exe = $c.Substring(1, $fin - 1)
        $r.ArgLinea = $c.Substring($fin + 1).Trim()
        return $r
    }
    $m = [Regex]::Match($c, '^(.*?\.exe)(\s.*)?$', 'IgnoreCase')
    if ($m.Success) {
        $r.Exe = $m.Groups[1].Value.Trim()
        $r.ArgLinea = $m.Groups[2].Value.Trim()
        return $r
    }
    $partes = $c.Split(' ')
    $r.Exe = $partes[0]
    if ($partes.Length -gt 1) { $r.ArgLinea = ($partes[1..($partes.Length - 1)] -join ' ') }
    return $r
}

# ---------------------------------------------------------------------
#  Cosas del sistema que nunca se tocan: se muestran en gris.
# ---------------------------------------------------------------------
$script:PatronesSistema = @(
    # navegadores, tiendas y piezas de Windows
    'microsoft edge', 'msedge', 'webview2', 'edge update', 'edgewebview', 'microsoftedge', 'edge.stable',
    'microsoft store', 'windowsstore', 'storepurchaseapp', 'services.store', 'desktopappinstaller', 'winget',
    'windows security', 'windows defender', 'defender', 'sechealthui', 'securityhealth', 'security center',
    'windows terminal', 'windowsterminal', 'powershell',
    'microsoft windows', 'windows subsystem', 'wsl', 'hyper-v', 'bitlocker',
    # runtimes, frameworks y redistribuibles
    '.net', 'net framework', 'net runtime', 'net native', 'asp.net', 'dotnet', 'netcore', 'net standard',
    'desktop runtime', 'windows app runtime', 'windowsappruntime', 'appx runtime',
    'visual c++', 'vcredist', 'vc_redist', 'vclibs', 'msvcp', 'visual studio installer',
    'directx', 'vulkan', 'physx', 'openal', 'xna', 'slimdx', 'gameinput', 'game bar',
    'xbox identity', 'gaming services', 'uixaml', 'microsoft.ui.xaml', 'hostfxr',
    'windows sdk', 'windows kits', 'codec', 'image extension', 'video extension',
    # drivers
    'windows driver', 'driver package', 'nvidia', 'realtek', 'amd chipset', 'intel(r)', 'intel driver', 'chipset',
    # dependencias de otras apps
    'easy anti-cheat', 'battleye', 'social club', 'bonjour', 'java',
    # servicios y motores de actualizacion
    # seguridad y controles del equipo
    'antivirus', 'avast', 'kaspersky', 'bitdefender', 'mcafee', 'norton', 'eset security', 'malwarebytes',
    'synaptics', 'elan touchpad', 'touchpad', 'hotkey', 'dolby', 'bluetooth', 'wireless lan', 'intel ', 'amd software',
    'update for', 'updater', 'update service', 'google update', 'adobe updater', 'service',
    'microsoft update health', 'windows update'
)

function Test-Bloqueada {
    param([string]$Nombre, [string]$Id)
    $t = (([string]$Nombre) + ' ' + ([string]$Id)).ToLower()
    if ($t.Trim() -eq '') { return $false }
    foreach ($p in $script:PatronesSistema) {
        if ($t.Contains($p)) { return $true }
    }
    return $false
}


# ---------------------------------------------------------------------
#  Paquetes de Windows que nunca se tocan, por nombre de paquete.
#  La Tienda va primero: sin ella no se puede reinstalar nada.
# ---------------------------------------------------------------------
$script:PaquetesSiempreBloqueados = @(
    'microsoft.windowsstore', 'microsoft.storepurchaseapp', 'microsoft.desktopappinstaller',
    'microsoft.windowsappruntime', 'microsoft.services.store', 'microsoft.sechealthui',
    'microsoft.windowsterminal', 'microsoft.windowsnotepad', 'microsoft.paint',
    'microsoft.windowscalculator', 'microsoft.microsoftstickynotes', 'microsoft.screensketch',
    'microsoft.windows.photos', 'microsoft.windowscamera', 'microsoft.windowsalarms',
    'microsoft.outlookforwindows', 'microsoft.windowscommunicationsapps', 'microsoft.yourphone',
    'microsoft.gamingapp', 'microsoft.xbox', 'microsoft.zunemusic', 'microsoft.zunevideo',
    'microsoft.bingweather', 'microsoft.bingnews', 'microsoft.gethelp', 'microsoft.getstarted',
    'microsoft.winget', 'windows.immersivecontrolpanel', 'microsoftwindows.client',
    'microsoft.aad.brokerplugin', 'microsoft.accountcontrol', 'microsoft.windows.devices',
    'microsoft.ui.xaml', 'microsoft.vclibs', 'microsoft.net.native', 'microsoft.windows.terminal'
)

# ---------------------------------------------------------------------
#  Decide si una app es del sistema. Se usa al armar la lista y otra vez
#  al aplicar, para que una fila marcada no se borre si es del sistema.
# ---------------------------------------------------------------------
function Get-EsSistema {
    param($App)
    if ($null -eq $App) { return $true }
    if ($App.SinDesinstalador) { return $true }
    if (Test-Bloqueada $App.Nombre ([string]$App.Id + ' ' + [string]$App.PackageFullName)) { return $true }
    $carpeta = ([string]$App.CarpetaRaw).ToLower()
    if ($carpeta.StartsWith('c:\windows')) { return $true }
    if ($App.Tipo -eq 'Store') {
        if ($App.NoRemovible) { return $true }
        $paquete = ([string]$App.Id).ToLower()
        if ($paquete -ne '') {
            foreach ($b in $script:PaquetesSiempreBloqueados) {
                if ($paquete.StartsWith($b)) { return $true }
            }
        }
        if (([string]$App.Publicador).ToLower().StartsWith('cn=microsoft')) { return $true }
    }
    return $false
}

function Test-EsAdmin {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $pr = New-Object Security.Principal.WindowsPrincipal($id)
        return $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

# ---------------------------------------------------------------------
#  Tamano real de una carpeta en bytes. -1 si no se pudo medir.
#  Es lento a proposito: solo corre cuando el usuario lo pide.
# ---------------------------------------------------------------------
function Get-TamanoCarpeta {
    param([string]$Ruta)
    if ([string]::IsNullOrWhiteSpace($Ruta)) { return [long]-1 }
    $r = $Ruta.Trim().Trim('"')
    try {
        if (-not (Test-Path -LiteralPath $r -PathType Container)) { return [long]-1 }
    } catch {
        return [long]-1
    }
    $total = [long]0
    try {
        $archivos = @(Get-ChildItem -LiteralPath $r -Recurse -Force -File -ErrorAction SilentlyContinue)
        foreach ($f in $archivos) {
            if ($null -eq $f) { continue }
            try { $total = $total + [long]$f.Length } catch { }
        }
    } catch {
        return [long]-1
    }
    return $total
}

# ---------------------------------------------------------------------
#  Bytes a texto legible: "900 MB", "1,2 GB". Vacio si no se sabe.
# ---------------------------------------------------------------------
function Format-Tamano {
    param([long]$Bytes)
    if ($Bytes -le 0) { return '' }
    $mb = [double]$Bytes / 1048576.0
    $mbRed = [long][Math]::Round($mb)
    if ($mbRed -lt 1) { return '< 1 MB' }
    if ($mbRed -lt 1024) {
        return ([string]$mbRed + ' MB')
    }
    $gb = [double]$Bytes / 1073741824.0
    $txt = $gb.ToString('0.0', [System.Globalization.CultureInfo]::InvariantCulture)
    $txt = $txt.Replace('.', ',')
    if ($txt.EndsWith(',0')) { $txt = $txt.Substring(0, $txt.Length - 2) }
    return ($txt + ' GB')
}

# ---------------------------------------------------------------------
#  Arma la lista de aplicaciones con datos reales del sistema.
# ---------------------------------------------------------------------
function Get-Apps {
    $lista = New-Object System.Collections.ArrayList
    $userAssist = @(Get-UserAssist)
    $usoRegistrado = Get-UsoRegistrado

    # --- procesos vivos (una sola vez, para no repetir Get-Process) ---
    $procs = New-Object System.Collections.ArrayList
    $todos = @()
    try { $todos = @(Get-Process -ErrorAction SilentlyContinue) } catch { $todos = @() }
    foreach ($p in $todos) {
        if ($null -eq $p) { continue }
        $ruta = ''
        try { $ruta = [string]$p.Path } catch { $ruta = '' }
        if ($null -eq $ruta) { $ruta = '' }
        $ram = [long]0
        try { $ram = [long]$p.WorkingSet64 } catch { $ram = [long]0 }
        $o = New-Object psobject -Property @{
            Id = [int]$p.Id
            Nombre = ([string]$p.ProcessName).ToLower()
            Ram = $ram
            Ruta = $ruta.ToLower()
        }
        [void]$procs.Add($o)
    }

    # --- apps clasicas (desinstaladores en el registro) ---
    $raices = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
    )
    $vistos = @{}
    foreach ($raiz in $raices) {
        if (-not (Test-Path -LiteralPath $raiz)) { continue }
        $subclaves = @()
        try { $subclaves = @(Get-ChildItem -LiteralPath $raiz -ErrorAction SilentlyContinue) } catch { $subclaves = @() }
        foreach ($k in $subclaves) {
            if ($null -eq $k) { continue }
            $props = $null
            try { $props = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction Stop } catch { $props = $null }
            if ($null -eq $props) { continue }
            $nombre = ''
            try { $nombre = [string]$props.DisplayName } catch { $nombre = '' }
            if ([string]::IsNullOrWhiteSpace($nombre)) { continue }
            $nombre = $nombre.Trim()
            if ($nombre -match '^KB[0-9]{6,}') { continue }
            if ($null -ne $props.SystemComponent -and [int]$props.SystemComponent -eq 1) { continue }
            if ($null -ne $props.ParentKeyName) { continue }
            if ($null -ne $props.ReleaseType) {
                $rt = [string]$props.ReleaseType
                if ($rt -match '(?i)update|hotfix|security') { continue }
            }
            $version = ''
            try { $version = [string]$props.DisplayVersion } catch { $version = '' }
            $claveDedup = ($nombre + '|' + $version).ToLower()
            if ($vistos.ContainsKey($claveDedup)) { continue }
            $vistos[$claveDedup] = $true

            $kb = 0
            try { if ($null -ne $props.EstimatedSize) { $kb = [int]$props.EstimatedSize } } catch { $kb = 0 }
            $icono = ''
            try { $icono = [string]$props.DisplayIcon } catch { $icono = '' }
            $quiet = ''
            try { $quiet = [string]$props.QuietUninstallString } catch { $quiet = '' }
            $uninst = ''
            try { $uninst = [string]$props.UninstallString } catch { $uninst = '' }
            $instLoc = ''
            try { $instLoc = [string]$props.InstallLocation } catch { $instLoc = '' }
            $sinDesinstalador = $false
            if ([string]::IsNullOrWhiteSpace($quiet) -and [string]::IsNullOrWhiteSpace($uninst)) { $sinDesinstalador = $true }

            $editor = ''
            try { $editor = [string]$props.Publisher } catch { $editor = '' }
            if ($null -eq $editor) { $editor = '' }
            $rutaExe = Get-RutaDeIcono $icono
            $exe = ''
            if ($rutaExe -ne '') {
                try { $exe = ([IO.Path]::GetFileNameWithoutExtension($rutaExe)).ToLower() } catch { $exe = '' }
            }
            # update.exe, setup.exe, etc. los comparten muchos programas
            if ($exe -match $script:ExeGenericos) { $exe = '' }
            $tam = [long]-1
            if ($kb -gt 0) { $tam = [long]$kb * 1024 }

            $a = New-Object psobject -Property @{
                Nombre = $nombre
                Tipo = 'Clasica'
                Id = [string]$k.PSChildName
                Version = $version
                Editor = $editor
                PackageFullName = ''
                FamilyName = ''
                Exe = $exe
                RutaExe = $rutaExe
                CarpetaRaw = $instLoc
                Carpeta = (Get-CarpetaSegura $instLoc)
                Quiet = $quiet
                Uninst = $uninst
                SinDesinstalador = $sinDesinstalador
                TamDisco = $tam
                Ram = [long]0
                RamTxt = ''
                DiscoTxt = ''
                Veces = [long]-1
                VecesTxt = ' '
                Ultima = ''
                UltimaDT = $null
                Dias = [int]99999
                TieneDato = $false
                Candidata = ''
                RangoUso = [int]2
                Sistema = $false
                Nota = ''
                MarcarBorrar = $false
                MarcarOptimizar = $false
            EnUso = $false
            PuntajeUso = 0
            AccesoExe = $null
            AccesoExeTxt = ''
            TiempoMin = [long]-1
            TiempoTxt = ''
            Publicador = ''
            NoRemovible = $false
            }
            [void]$lista.Add($a)
        }
    }

    # --- apps de la Store ---
    $paquetes = @()
    try { $paquetes = @(Get-AppxPackage -ErrorAction SilentlyContinue) } catch { $paquetes = @() }
    $vistosAppx = @{}
    foreach ($pk in $paquetes) {
        if ($null -eq $pk) { continue }
        $nombre = ''
        try { $nombre = [string]$pk.Name } catch { $nombre = '' }
        if ([string]::IsNullOrWhiteSpace($nombre)) { continue }
        $esMarco = $false
        try { if ($pk.IsFramework) { $esMarco = $true } } catch { }
        try { if ($pk.IsResourcePackage) { $esMarco = $true } } catch { }
        if ($esMarco) { continue }
        $claveAppx = $nombre.ToLower()
        if ($vistosAppx.ContainsKey($claveAppx)) { continue }
        $vistosAppx[$claveAppx] = $true
        $full = ''
        try { $full = [string]$pk.PackageFullName } catch { $full = '' }
        $family = ''
        try { $family = [string]$pk.PackageFamilyName } catch { $family = '' }
        $loc = ''
        try { $loc = [string]$pk.InstallLocation } catch { $loc = '' }
        $publicador = ''
        try { $publicador = [string]$pk.Publisher } catch { $publicador = '' }
        if ($null -eq $publicador) { $publicador = '' }
        $noRemovible = $false
        try { if ($pk.NonRemovable) { $noRemovible = $true } } catch { $noRemovible = $false }
        $editor = ''
        try { $editor = [string]$pk.PublisherDisplayName } catch { $editor = '' }
        if ($null -eq $editor) { $editor = '' }
        $carpetaAppx = ''
        if (-not [string]::IsNullOrWhiteSpace($loc)) {
            $carpetaAppx = $loc.Trim().Trim('"').ToLower().TrimEnd('\') + '\'
        }
        $a = New-Object psobject -Property @{
            Nombre = $nombre
            Tipo = 'Store'
            Id = $family
            Version = ''
            Editor = $editor
            Publicador = $publicador
            NoRemovible = $noRemovible
            PackageFullName = $full
            FamilyName = $family
            Exe = ''
            RutaExe = ''
            CarpetaRaw = $loc
            Carpeta = $carpetaAppx
            Quiet = ''
            Uninst = ''
            SinDesinstalador = $false
            TamDisco = [long]-1
            Ram = [long]0
            RamTxt = ''
            DiscoTxt = ''
            Veces = [long]-1
            VecesTxt = ' '
            Ultima = ''
            UltimaDT = $null
            Dias = [int]99999
            TieneDato = $false
            Candidata = ''
            RangoUso = [int]2
            Sistema = $false
            Nota = ''
            MarcarBorrar = $false
            MarcarOptimizar = $false
            EnUso = $false
            PuntajeUso = 0
            AccesoExe = $null
            AccesoExeTxt = ''
            TiempoMin = [long]-1
            TiempoTxt = ''
        }
        [void]$lista.Add($a)
    }

    # --- completar RAM, uso de Windows y textos de pantalla ---
    $hoy = Get-Date
    foreach ($a in $lista) {
        $suma = [long]0
        $vistosPid = @{}
        foreach ($p in $procs) {
            $coincide = $false
            if ($a.Exe -ne '' -and $p.Nombre -eq $a.Exe) { $coincide = $true }
            if (-not $coincide -and $a.Carpeta -ne '' -and $p.Ruta -ne '') {
                if ($p.Ruta.StartsWith($a.Carpeta)) { $coincide = $true }
            }
            if ($coincide) {
                if (-not $vistosPid.ContainsKey($p.Id)) {
                    $vistosPid[$p.Id] = $true
                    $suma = $suma + $p.Ram
                }
            }
        }
        $a.Ram = $suma
        $a.EnUso = $false
        if ($a.Ram -gt 0) { $a.EnUso = $true }

        # --- uso registrado por Windows (UserAssist) ---
        # puntaje 2 = coincide el exe, la carpeta o el paquete (fiable)
        # puntaje 1 = coincide solo una palabra del nombre visible (aproximado)
        $tokens = New-Object System.Collections.ArrayList
        $trozos = ([string]$a.Nombre).ToLower().Split(' ')
        foreach ($w in $trozos) {
            if ($w.Length -ge 5) { [void]$tokens.Add($w) }
        }
        $exeToken = ''
        if ($a.Exe -ne '') { $exeToken = $a.Exe + '.exe' }
        $famToken = ''
        if ($a.FamilyName -ne '') { $famToken = $a.FamilyName.ToLower() }

        $mejor = $null
        $mejorPunt = 0
        foreach ($u in $userAssist) {
            $punt = 0
            if ($exeToken -ne '' -and $u.Clave.Contains($exeToken)) { $punt = 2 }
            if ($punt -eq 0 -and $a.Carpeta -ne '' -and $u.Clave.Contains($a.Carpeta)) { $punt = 2 }
            if ($punt -eq 0 -and $famToken -ne '' -and $u.Clave.Contains($famToken)) { $punt = 2 }
            if ($punt -eq 0) {
                foreach ($t in $tokens) {
                    if ($t -ne '' -and $u.Clave.Contains($t)) { $punt = 1; break }
                }
            }
            if ($punt -eq 0) { continue }
            if ($null -eq $mejor) { $mejor = $u; $mejorPunt = $punt; continue }
            if ($punt -gt $mejorPunt) { $mejor = $u; $mejorPunt = $punt; continue }
            if ($punt -eq $mejorPunt -and $null -ne $u.Ultima) {
                if ($null -eq $mejor.Ultima) { $mejor = $u }
                elseif ($u.Ultima -gt $mejor.Ultima) { $mejor = $u }
            }
        }

        if ($null -ne $mejor) {
            $a.TieneDato = $true
            $a.PuntajeUso = $mejorPunt
            if ($mejor.Veces -gt 0) { $a.Veces = [long]$mejor.Veces }
            if ($null -ne $mejor.Ultima) {
                $a.Ultima = $mejor.Ultima.ToString('yyyy-MM-dd')
                $a.UltimaDT = $mejor.Ultima
                $d = [int]($hoy - $mejor.Ultima).Days
                if ($d -lt 0) { $d = 0 }
                $a.Dias = $d
            }
        }

        # --- lo medido por el registro propio manda sobre lo de Windows ---
        $medido = Get-UsoDeApp $a $usoRegistrado
        if ($null -ne $medido) {
            $a.TieneDato = $true
            $a.Veces = [long]$medido.Veces
            $a.TiempoMin = [long]$medido.Minutos
            $a.TiempoTxt = Format-Tiempo $a.TiempoMin
            $a.Ultima = $medido.Ultima.ToString('yyyy-MM-dd')
            $a.UltimaDT = $medido.Ultima
            $d2 = [int]($hoy - $medido.Ultima).Days
            if ($d2 -lt 0) { $d2 = 0 }
            $a.Dias = $d2
        }

        # --- dato secundario: ultimo acceso al .exe (no es uso real) ---
        $a.AccesoExe = $null
        $a.AccesoExeTxt = ''
        if ($a.RutaExe -ne '') {
            try {
                if (Test-Path -LiteralPath $a.RutaExe -PathType Leaf) {
                    $fi = Get-Item -LiteralPath $a.RutaExe -ErrorAction Stop
                    $la = $fi.LastAccessTime
                    if ($la.Year -ge 2000 -and $la -le $hoy.AddDays(1)) {
                        $a.AccesoExe = $la
                        $a.AccesoExeTxt = $la.ToString('yyyy-MM-dd')
                    }
                }
            } catch { }
        }

        # --- candidata: solo con datos reales y con el proceso detenido ---
        $a.Candidata = ''
        if (-not $a.EnUso) {
            if ($a.TieneDato -and $a.PuntajeUso -ge 2) {
                if ($a.Ultima -ne '' -and $a.Dias -ge 60) {
                    $a.Candidata = '60+ dias'
                } elseif ($a.Veces -lt 1 -and $a.Ultima -eq '') {
                    # contador en cero: puede ser que Windows no lo registre,
                    # asi que solo cuenta si el .exe tampoco se toco hace poco
                    $tocado = $false
                    if ($null -ne $a.AccesoExe) {
                        if (($hoy - $a.AccesoExe).Days -lt 30) { $tocado = $true }
                    }
                    if (-not $tocado) { $a.Candidata = 'nunca' }
                }
            }
        }
        if ($a.Candidata -eq 'nunca') { $a.RangoUso = 0 }
        elseif ($a.Candidata -ne '') { $a.RangoUso = 1 }
        else { $a.RangoUso = 2 }

        $a.Sistema = (Get-EsSistema $a)
        $a.RamTxt = Format-Tamano $a.Ram
        $a.DiscoTxt = Format-Tamano $a.TamDisco
        if ($a.Veces -ge 0) { $a.VecesTxt = [string]$a.Veces }
        Set-Nota $a
    }

    foreach ($plan in @(Get-PlanesOptimizacion $lista -SoloApps)) {
        Add-Member -InputObject $plan.App -MemberType NoteProperty -Name Optimizable -Value $plan.Texto -Force
        Set-Nota $plan.App
    }

    # lo que no se puede quitar sin tocar Windows no se muestra
    $visibles = @()
    $ocultas = 0
    foreach ($a in $lista) {
        if ($a.Sistema) { $ocultas = $ocultas + 1 }
        else { $visibles = $visibles + $a }
    }
    $script:Ocultas = $ocultas
    $ordenada = @($visibles | Sort-Object -Property Nombre)
    return $ordenada
}

# ---------------------------------------------------------------------
#  BORRAR: desinstala de verdad. Devuelve una nota corta para el resumen.
# ---------------------------------------------------------------------
function Remove-AppSeleccionada {
    param($App)

    if ($App.Tipo -eq 'Store') {
        if ([string]::IsNullOrWhiteSpace($App.PackageFullName)) {
            throw 'No se sabe el nombre interno del paquete.'
        }
        try {
            Remove-AppxPackage -Package $App.PackageFullName -ErrorAction Stop
        } catch {
            throw ('Windows no dejo quitarla: ' + $_.Exception.Message)
        }
        return ' (app de la Store)'
    }

    $comando = $App.Quiet
    if ([string]::IsNullOrWhiteSpace($comando)) { $comando = $App.Uninst }
    if ([string]::IsNullOrWhiteSpace($comando)) {
        throw 'No tiene desinstalador registrado (no se puede borrar sin tocar archivos a mano).'
    }

    $partes = Split-Comando $comando
    $exe = $partes.Exe
    $argLinea = $partes.ArgLinea
    if ([string]::IsNullOrWhiteSpace($exe)) { throw 'No se pudo leer el desinstalador.' }

    # Un instalador MSI suele estar registrado como /I (modificar); /X desinstala.
    $esMsi = $false
    try { if ([IO.Path]::GetFileName($exe) -match '(?i)^msiexec') { $esMsi = $true } } catch { $esMsi = $false }
    if ($esMsi) {
        if ($argLinea -match '(?i)^\s*/I') {
            $argLinea = [Regex]::Replace($argLinea, '(?i)^(\s*)/I', '$1/X')
        }
        if ($argLinea -notmatch '(?i)/q') { $argLinea = ($argLinea + ' /qb').Trim() }
    }

    # resolver la ruta del desinstalador
    $exeReal = $exe
    $existe = $false
    try { $existe = Test-Path -LiteralPath $exeReal -PathType Leaf } catch { $existe = $false }
    if (-not $existe) {
        $soloNombre = $exe
        try { $soloNombre = [IO.Path]::GetFileName($exe) } catch { $soloNombre = $exe }
        $candidatos = New-Object System.Collections.ArrayList
        if ($env:WINDIR) {
            [void]$candidatos.Add((Join-Path $env:WINDIR ('System32\' + $soloNombre)))
            [void]$candidatos.Add((Join-Path $env:WINDIR ('SysWOW64\' + $soloNombre)))
        }
        foreach ($c in $candidatos) {
            try {
                if (Test-Path -LiteralPath $c -PathType Leaf) { $exeReal = $c; $existe = $true; break }
            } catch { }
        }
    }
    if (-not $existe) { throw ('No encuentro el desinstalador: ' + $exe) }

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exeReal
    $psi.Arguments = $argLinea
    $psi.UseShellExecute = $true
    $proc = $null
    try {
        $proc = [System.Diagnostics.Process]::Start($psi)
    } catch {
        throw ('No se pudo ejecutar el desinstalador: ' + $_.Exception.Message)
    }
    if ($null -eq $proc) { throw 'El desinstalador no arranco.' }

    # esperar hasta 4 minutos manteniendo la ventana viva
    $vueltas = 0
    while ($vueltas -lt 800) {
        $listo = $false
        try { $listo = $proc.HasExited } catch { $listo = $true }
        if ($listo) { break }
        Start-Sleep -Milliseconds 300
        [System.Windows.Forms.Application]::DoEvents()
        $vueltas = $vueltas + 1
    }
    $terminado = $false
    try { $terminado = $proc.HasExited } catch { $terminado = $true }
    if (-not $terminado) {
        throw 'El desinstalador sigue abierto: complételo manualmente y luego pulse Volver a medir.'
    }
    $codigo = 0
    try { $codigo = $proc.ExitCode } catch { $codigo = 0 }
    if ($codigo -eq 3010 -or $codigo -eq 1641) { return ' (reinicia el equipo para terminar)' }
    if ($codigo -ne 0) {
        throw ('El desinstalador termino con codigo ' + $codigo + ' (cancelado o con error).')
    }
    return ''
}

# ---------------------------------------------------------------------
#  OPTIMIZAR: cierra programas y desactiva su arranque con Windows.
#  Solo lo del usuario actual, solo con su permiso y sin borrar nada:
#  el arranque se desactiva igual que en el Administrador de tareas.
# ---------------------------------------------------------------------
$script:RutaArranques = Join-Path $script:RutaDatos 'arranques_desactivados.txt'
$script:ClaveRun = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$script:ClaveAprobado = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'

function Test-ProgramaProtegido {
    param([string]$Nombre, [string]$Ruta, [string]$Producto)
    $n = ([string]$Nombre).ToLower()
    if (@('explorer', 'powershell', 'pwsh', 'conhost', 'cmd', 'marea', 'taskmgr') -contains $n) { return $true }
    if ($env:WINDIR -and ([string]$Ruta).ToLower().StartsWith($env:WINDIR.ToLower() + '\')) { return $true }
    $t = $n + ' ' + ([string]$Producto).ToLower()
    if ($t -match 'antivirus|avast|\bavg|kaspersky|bitdefender|norton|mcafee|\beset\b|egui|malwarebytes|mbam|sophos|securityhealth|defender|firewall') { return $true }
    return (Test-Bloqueada $n ([string]$Producto))
}

function Test-CoincideApp {
    param($App, [string]$Exe, [string]$Ruta)
    $enCarpeta = ($App.Carpeta -ne '' -and $Ruta -ne '' -and $Ruta.StartsWith($App.Carpeta))
    if ($enCarpeta) { return $true }
    if ($App.Exe -eq '' -or $Exe -ne $App.Exe) { return $false }
    # mismo nombre de .exe pero en otra carpeta: no es la misma app
    return ($App.Carpeta -eq '' -or $Ruta -eq '')
}

function Get-EntradasArranque {
    $crudas = @()
    try {
        $item = Get-Item -LiteralPath $script:ClaveRun -ErrorAction Stop
        foreach ($n in @($item.GetValueNames())) {
            if ([string]::IsNullOrEmpty($n)) { continue }
            $p = Split-Comando ([Environment]::ExpandEnvironmentVariables([string]$item.GetValue($n)))
            $crudas += @{ Nombre = $n; Origen = 'Run'; Ruta = [string]$p.Exe; ArgLinea = [string]$p.ArgLinea }
        }
    } catch { }
    try {
        $carpeta = [Environment]::GetFolderPath('Startup')
        $shell = New-Object -ComObject WScript.Shell
        foreach ($f in @(Get-ChildItem -LiteralPath $carpeta -File -ErrorAction SilentlyContinue)) {
            if ($f.Name -eq 'desktop.ini') { continue }
            $ruta = $f.FullName
            $argumentos = ''
            if ($f.Extension -eq '.lnk') {
                $lnk = $shell.CreateShortcut($f.FullName)
                $ruta = [string]$lnk.TargetPath
                $argumentos = [string]$lnk.Arguments
            }
            $crudas += @{ Nombre = $f.Name; Origen = 'StartupFolder'; Ruta = $ruta; ArgLinea = $argumentos }
        }
    } catch { }

    $lista = @()
    foreach ($c in $crudas) {
        if ($c.Nombre -like 'Marea*') { continue }
        $exe = ''
        # apps tipo Discord arrancan con Update.exe --processStart App.exe
        if ($c.ArgLinea -match '--processStart[= ]+"?([^" ]+)\.exe') {
            $exe = $Matches[1].ToLower()
        } else {
            try { $exe = ([string][IO.Path]::GetFileNameWithoutExtension($c.Ruta)).ToLower() } catch { $exe = '' }
            if ($exe -match $script:ExeGenericos) { $exe = '' }
        }
        if (Test-ProgramaProtegido ($c.Nombre + ' ' + $exe) $c.Ruta '') { continue }
        $activa = $true
        try {
            $v = (Get-Item -LiteralPath ($script:ClaveAprobado + '\' + $c.Origen) -ErrorAction Stop).GetValue($c.Nombre)
            if ($null -ne $v -and ($v[0] % 2) -eq 1) { $activa = $false }
        } catch { }
        if (-not $activa) { continue }
        $lista += New-Object psobject -Property @{ Nombre = [string]$c.Nombre; Origen = [string]$c.Origen; Exe = $exe; Ruta = ([string]$c.Ruta).ToLower() }
    }
    return $lista
}

function Set-EstadoArranque {
    param([string]$Origen, [string]$Nombre, [bool]$Activo)
    $clave = $script:ClaveAprobado + '\' + $Origen
    if (-not (Test-Path -LiteralPath $clave)) { [void](New-Item -Path $clave -Force -ErrorAction Stop) }
    $bytes = New-Object byte[] 12
    if ($Activo) {
        $bytes[0] = 2
    } else {
        $bytes[0] = 3
        [BitConverter]::GetBytes((Get-Date).ToFileTime()).CopyTo($bytes, 4)
    }
    [void](New-ItemProperty -LiteralPath $clave -Name $Nombre -Value $bytes -PropertyType Binary -Force -ErrorAction Stop)
}

function Get-ProcesosUsuario {
    $sesion = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
    $lista = @()
    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
        try {
            if ($p.SessionId -ne $sesion -or $p.Id -eq $PID) { continue }
            $ruta = [string]$p.Path
            if ($ruta -eq '') { continue }
            $producto = ''
            try { $producto = [string]$p.MainModule.FileVersionInfo.ProductName } catch { }
            if (Test-ProgramaProtegido $p.ProcessName $ruta $producto) { continue }
            $lista += New-Object psobject -Property @{ Id = $p.Id; Nombre = ([string]$p.ProcessName).ToLower(); Ruta = $ruta.ToLower(); Ram = [long]$p.WorkingSet64; Producto = $producto }
        } catch { }
    }
    return $lista
}

function New-PlanOptimizacion {
    param([string]$Nombre, [string]$Tipo, $App, $Procesos, $Arranques)
    $ram = [long]0
    foreach ($p in @($Procesos)) { $ram += $p.Ram }
    $partes = @()
    if (@($Procesos).Count -gt 0) { $partes += ('cerrar ' + @($Procesos).Count + ' proceso(s), ' + (Format-Tamano $ram)) }
    if (@($Arranques).Count -gt 0) { $partes += 'quitar del arranque' }
    return New-Object psobject -Property @{ Nombre = $Nombre; Tipo = $Tipo; App = $App; Procesos = @($Procesos); Arranques = @($Arranques); Ram = $ram; Texto = ($partes -join ' + ') }
}

# Arma la lista de todo lo que se puede optimizar. No cambia nada.
# Con -SoloApps se limita a las apps recibidas.
function Get-PlanesOptimizacion {
    param($Apps, [switch]$SoloApps)
    $procs = @(Get-ProcesosUsuario)
    $entradas = @(Get-EntradasArranque)
    $usados = @{}
    $usadas = @{}
    $planes = @()

    foreach ($a in @($Apps)) {
        if ($null -eq $a -or $a.Sistema) { continue }
        $ps = @($procs | Where-Object { -not $usados.ContainsKey($_.Id) -and (Test-CoincideApp $a $_.Nombre $_.Ruta) })
        $es = @($entradas | Where-Object { -not $usadas.ContainsKey($_.Origen + '|' + $_.Nombre) -and (Test-CoincideApp $a $_.Exe $_.Ruta) })
        if ($ps.Count -eq 0 -and $es.Count -eq 0) { continue }
        foreach ($p in $ps) { $usados[$p.Id] = $true }
        foreach ($e in $es) { $usadas[$e.Origen + '|' + $e.Nombre] = $true }
        $planes += New-PlanOptimizacion $a.Nombre 'App instalada' $a $ps $es
    }
    if ($SoloApps) { return $planes }

    foreach ($e in $entradas) {
        if ($usadas.ContainsKey($e.Origen + '|' + $e.Nombre)) { continue }
        $ps = @($procs | Where-Object { -not $usados.ContainsKey($_.Id) -and $e.Exe -ne '' -and $_.Nombre -eq $e.Exe })
        foreach ($p in $ps) { $usados[$p.Id] = $true }
        $planes += New-PlanOptimizacion $e.Nombre 'Arranca con Windows' $null $ps @($e)
    }

    # programas portatiles o sin desinstalador que estan gastando memoria
    $resto = @($procs | Where-Object { -not $usados.ContainsKey($_.Id) })
    foreach ($g in @($resto | Group-Object -Property Ruta)) {
        $plan = New-PlanOptimizacion '' 'Otro programa abierto' $null @($g.Group) @()
        if ($plan.Ram -lt 50MB) { continue }
        $primero = $g.Group[0]
        $plan.Nombre = $primero.Nombre
        if ($primero.Producto -ne '') { $plan.Nombre = $primero.Producto }
        $planes += $plan
    }
    return @($planes | Sort-Object -Property Ram -Descending)
}

# Aplica un plan que el usuario ya acepto. Devuelve un texto con lo hecho.
function Invoke-Optimizacion {
    param($Plan)
    $vivos = @()
    foreach ($info in @($Plan.Procesos)) {
        try {
            $p = Get-Process -Id $info.Id -ErrorAction Stop
            # el numero de proceso se puede reutilizar: confirmar que es el mismo
            if (([string]$p.Path).ToLower() -eq $info.Ruta) { $vivos += $p }
        } catch { }
    }
    $conVentana = @($vivos | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero })
    foreach ($p in $conVentana) { try { [void]$p.CloseMainWindow() } catch { } }
    for ($i = 0; $i -lt 20 -and @($conVentana | Where-Object { -not $_.HasExited }).Count -gt 0; $i++) {
        Start-Sleep -Milliseconds 300
        [System.Windows.Forms.Application]::DoEvents()
    }
    $abiertas = 0
    foreach ($p in $conVentana) {
        try { $p.Refresh(); if (-not $p.HasExited -and $p.MainWindowHandle -ne [IntPtr]::Zero) { $abiertas++ } } catch { }
    }

    $cerrados = 0
    $avisos = @()
    if ($abiertas -gt 0) {
        $avisos += 'sigue abierta (puede tener trabajo sin guardar): ciérrela manualmente'
    } else {
        foreach ($p in $vivos) {
            try {
                if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction Stop }
                $cerrados++
            } catch {
                try { if ($p.HasExited) { $cerrados++ } else { $avisos += ('no pude cerrar ' + $p.ProcessName) } } catch { $cerrados++ }
            }
        }
    }

    $quitados = 0
    foreach ($e in @($Plan.Arranques)) {
        try {
            Set-EstadoArranque $e.Origen $e.Nombre $false
            $quitados++
            if (-not (Test-Path -LiteralPath $script:RutaDatos)) { [void](New-Item -ItemType Directory -Path $script:RutaDatos -Force) }
            Add-Content -LiteralPath $script:RutaArranques -Value ($e.Origen + '|' + $e.Nombre) -Encoding UTF8
        } catch {
            $avisos += ('no pude quitar el arranque ' + $e.Nombre)
        }
    }

    $t = ''
    if ($cerrados -gt 0) { $t += ' (' + $cerrados + ' proceso(s) cerrados)' }
    if ($quitados -gt 0) { $t += ' (' + $quitados + ' arranque(s) desactivados)' }
    if ($avisos.Count -gt 0) { $t += ' Aviso: ' + ($avisos -join '; ') }
    if ($t -eq '') { $t = ' (no habia nada que hacer)' }
    return $t
}

function Optimize-AppSeleccionada {
    param($App)
    $planes = @(Get-PlanesOptimizacion @($App) -SoloApps)
    if ($planes.Count -eq 0) { return ' (no habia nada corriendo ni arranque que quitar)' }
    return (Invoke-Optimizacion $planes[0])
}

# ---------------------------------------------------------------------
#  Diccionario de descripciones. Solo para apps conocidas: si una app
#  no esta aca, la frase se arma con datos reales del sistema.
# ---------------------------------------------------------------------
$script:Diccionario = @(
    @{ Patron = 'spotify'; Texto = 'Reproductor de musica en streaming, con catalogo de canciones y podcasts. Lo normal es dejarlo abierto todo el dia, y consume RAM aunque no lo estes mirando.' },
    @{ Patron = 'telegram'; Texto = 'Mensajeria instantanea con chats, canales y envio de archivos. Si lo cierras dejan de llegarte los mensajes hasta que lo vuelvas a abrir.' },
    @{ Patron = 'discord'; Texto = 'Chat de voz, texto y video pensado para comunidades y para jugar en grupo. Suele arrancar solo con Windows y quedarse en segundo plano.' },
    @{ Patron = 'steam'; Texto = 'Tienda y lanzador de juegos de Valve. Si lo borras perdes el acceso a los juegos instalados hasta que lo vuelvas a instalar.' },
    @{ Patron = 'epic games'; Texto = 'Tienda y lanzador de juegos de Epic Games. Hace falta para abrir los juegos que reclamas gratis cada semana.' },
    @{ Patron = 'battle.net'; Texto = 'Lanzador de los juegos de Blizzard, como Overwatch, Diablo o World of Warcraft. Sin el no arrancan esos juegos.' },
    @{ Patron = 'riot client'; Texto = 'Lanzador de los juegos de Riot, como Valorant o League of Legends. Se abre solo cada vez que inicias uno de esos juegos.' },
    @{ Patron = 'rockstar'; Texto = 'Lanzador de los juegos de Rockstar, como GTA o Red Dead Redemption. Hace falta tenerlo instalado para jugarlos.' },
    @{ Patron = 'ubisoft'; Texto = 'Lanzador de los juegos de Ubisoft. Se abre automaticamente cuando inicias un juego de ellos.' },
    @{ Patron = 'ea app'; Texto = 'Lanzador de los juegos de Electronic Arts. Es el reemplazo del viejo Origin.' },
    @{ Patron = 'gog galaxy'; Texto = 'Tienda y lanzador de juegos de GOG, sin proteccion anticopia. Sirve para instalar y jugar lo que compraste ahi.' },
    @{ Patron = 'curseforge'; Texto = 'Instalador y actualizador de mods para Minecraft y otros juegos. No hace falta si jugas sin mods.' },
    @{ Patron = 'minecraft'; Texto = 'Juego de construir y explorar mundos de bloques. Consume RAM y procesador mientras esta abierto.' },
    @{ Patron = 'valorant'; Texto = 'Juego de disparos por equipos con personajes con habilidades. Usa un anticheat que corre a nivel de sistema.' },
    @{ Patron = 'league of legends'; Texto = 'Juego de estrategia por equipos de cinco contra cinco. Usa el mismo lanzador de Riot.' },
    @{ Patron = 'google chrome'; Texto = 'Navegador web de Google. Abre un proceso por pestana, asi que suele ser el que mas RAM consume.' },
    @{ Patron = 'firefox'; Texto = 'Navegador web de Mozilla, con su propio motor. Alternativa a Chrome sin usar su tecnologia.' },
    @{ Patron = 'opera'; Texto = 'Navegador web que trae VPN y bloqueador de publicidad incluidos. Alternativa a Chrome.' },
    @{ Patron = 'brave'; Texto = 'Navegador web centrado en bloquear publicidad y rastreadores. Alternativa a Chrome.' },
    @{ Patron = 'microsoft edge'; Texto = 'Navegador web que viene con Windows. No se puede borrar desde aquí porque el sistema lo usa.' },
    @{ Patron = 'realtek'; Texto = 'Driver de audio de la placa madre. Si lo borras te quedas sin sonido en el equipo.' },
    @{ Patron = 'nvidia'; Texto = 'Driver y utilidades de la tarjeta de video. No conviene borrarlo: los juegos dejan de rendir bien.' },
    @{ Patron = 'radeon'; Texto = 'Driver de la tarjeta de video AMD. Hace falta para que la placa de video funcione como corresponde.' },
    @{ Patron = 'cpu-z'; Texto = 'Utilidad chica que muestra modelo, nucleos y velocidad del procesador y de la memoria. Sirve para revisar un PC que estas armando o vendiendo.' },
    @{ Patron = 'gpu-z'; Texto = 'Muestra los datos de la tarjeta de video: modelo, memoria y temperaturas. Util para revisar una GPU nueva o usada.' },
    @{ Patron = 'hwinfo'; Texto = 'Muestra temperaturas, voltajes y velocidades de todos los componentes. Sirve para detectar recalentamiento o una fuente floja.' },
    @{ Patron = 'hwmonitor'; Texto = 'Muestra temperaturas y voltajes del equipo en tiempo real. Es una version simple de HWiNFO.' },
    @{ Patron = 'crystaldiskinfo'; Texto = 'Muestra la salud y la temperatura de los discos. Sirve para saber si un disco esta por fallar antes de que se rompa.' },
    @{ Patron = 'msi afterburner'; Texto = 'Ajusta la velocidad y el ventilador de la tarjeta de video, y muestra datos en pantalla mientras jugas. Se usa para overclock y para vigilar temperaturas.' },
    @{ Patron = 'windirstat'; Texto = 'Dibuja que carpetas y archivos estan ocupando el disco. Sirve para encontrar que borrar cuando no queda espacio.' },
    @{ Patron = 'onedrive'; Texto = 'Sincroniza tus archivos con la nube de Microsoft. Consume RAM y disco aunque no lo estes usando.' },
    @{ Patron = 'vlc'; Texto = 'Reproductor de video y audio que abre casi cualquier formato sin instalar codecs. Sirve para ver peliculas y series.' },
    @{ Patron = 'zoom'; Texto = 'Videollamadas y reuniones. Instala controladores de camara y microfono que quedan en segundo plano.' },
    @{ Patron = 'whatsapp'; Texto = 'Mensajeria de WhatsApp en el escritorio. Hace falta el telefono para vincular la cuenta.' },
    @{ Patron = 'slack'; Texto = 'Chat de trabajo organizado por canales. Suele quedar abierto todo el dia y consumir bastante RAM.' },
    @{ Patron = 'microsoft teams'; Texto = 'Reuniones, llamadas y chat de trabajo o estudio. Es de los programas que mas RAM usan en segundo plano.' },
    @{ Patron = 'skype'; Texto = 'Llamadas y videollamadas por internet. Microsoft lo esta retirando a favor de Teams.' },
    @{ Patron = 'notion'; Texto = 'Notas y documentos en la nube, con bases de datos simples. Funciona como app de escritorio y como pagina web.' },
    @{ Patron = 'obs studio'; Texto = 'Graba la pantalla o transmite en vivo. Consume procesador y tarjeta de video mientras graba.' },
    @{ Patron = 'streamlabs'; Texto = 'Version de OBS pensada para transmitir en vivo con alertas y escenas. Consume lo mismo que OBS.' },
    @{ Patron = 'audacity'; Texto = 'Graba y edita audio en varias pistas. Sirve para cortar, limpiar o unir sonidos.' },
    @{ Patron = 'davinci'; Texto = 'Editor de video profesional, con correccion de color y efectos. Pide bastante RAM y una tarjeta de video decente.' },
    @{ Patron = 'capcut'; Texto = 'Editor de video simple para cortar y montar clips. Esta pensado para videos de redes sociales.' },
    @{ Patron = 'photoshop'; Texto = 'Editor de imagenes y fotos por capas. Pide RAM y disco para los archivos temporales mientras editas.' },
    @{ Patron = 'adobe acrobat'; Texto = 'Lee, firma y edita archivos PDF. La version completa es de pago.' },
    @{ Patron = 'foxit'; Texto = 'Lector de archivos PDF liviano. Alternativa a Acrobat.' },
    @{ Patron = 'winrar'; Texto = 'Comprime y descomprime archivos .rar y .zip. Es de pago, pero funciona igual sin registrarlo.' },
    @{ Patron = '7-zip'; Texto = 'Comprime y descomprime casi cualquier formato de archivo comprimido. Es gratis y muy liviano.' },
    @{ Patron = 'qbittorrent'; Texto = 'Descarga archivos por torrent. Consume disco y red mientras esta descargando.' },
    @{ Patron = 'utorrent'; Texto = 'Descarga archivos por torrent. Tiene fama de incluir publicidad en el instalador.' },
    @{ Patron = 'anydesk'; Texto = 'Permite controlar este PC desde otro lado, o al reves. Sirve para dar soporte a distancia.' },
    @{ Patron = 'teamviewer'; Texto = 'Control remoto y soporte a distancia. Pide cuenta para el uso personal.' },
    @{ Patron = 'logitech'; Texto = 'Configura el mouse, el teclado o los audifonos Logitech: botones, luces y perfiles. Suele quedarse en segundo plano.' },
    @{ Patron = 'razer'; Texto = 'Configura el mouse, el teclado o los audifonos Razer. Suele quedar corriendo en segundo plano.' },
    @{ Patron = 'corsair'; Texto = 'Configura el mouse, el teclado o la refrigeracion Corsair, incluidas las luces. Queda en segundo plano mientras el equipo esta encendido.' },
    @{ Patron = 'wallpaper engine'; Texto = 'Pone fondos animados en el escritorio. Consume RAM y tarjeta de video todo el tiempo.' },
    @{ Patron = 'malwarebytes'; Texto = 'Antivirus y antimalware de escaneo manual. Conviene tenerlo aunque sea apagado, para revisar algo puntual.' },
    @{ Patron = 'ccleaner'; Texto = 'Borra archivos temporales y entradas del registro. Ojo: a veces borra cosas que el usuario todavia necesita.' },
    @{ Patron = 'java'; Texto = 'Motor que necesitan algunos programas hechos en Java. Si nada de lo que usas lo pide, se puede quitar sin problema.' },
    @{ Patron = 'python'; Texto = 'Lenguaje de programacion con sus librerias. Hace falta si programas o si usas scripts que dependen de el.' },
    @{ Patron = 'node'; Texto = 'Entorno para correr programas hechos en JavaScript. Hace falta para herramientas de desarrollo.' },
    @{ Patron = 'git'; Texto = 'Control de versiones que se usa para programar. Guarda el historial de cambios de un proyecto.' },
    @{ Patron = 'visual c++'; Texto = 'Libreria que muchos programas necesitan para arrancar. No la borres: otras aplicaciones dejan de abrir.' },
    @{ Patron = 'net framework'; Texto = 'Libreria de Microsoft que muchos programas necesitan. No la borres.' },
    @{ Patron = 'desktop runtime'; Texto = 'Libreria de Microsoft que muchos programas necesitan. No la borres.' },
    @{ Patron = 'directx'; Texto = 'Componente de Windows que usan los juegos para dibujar en pantalla. No se toca.' },
    @{ Patron = 'windows terminal'; Texto = 'Ventana de linea de comandos de Windows. No se puede borrar desde aquí.' },
    @{ Patron = 'microsoft store'; Texto = 'Tienda de aplicaciones de Windows. Sin ella no se puede reinstalar nada.' }
)


function Get-Descripcion {
    param($App)
    $n = ([string]$App.Nombre).ToLower()
    foreach ($d in $script:Diccionario) {
        if ($n.Contains($d.Patron)) { return $d.Texto }
    }
    $partes = New-Object System.Collections.ArrayList
    if ($App.Tipo -eq 'Store') {
        if ($App.Editor -ne '') { [void]$partes.Add('Aplicacion de ' + $App.Editor + ', de la Microsoft Store.') }
        else { [void]$partes.Add('Aplicacion de la Microsoft Store.') }
    } else {
        if ($App.Editor -ne '') { [void]$partes.Add('Programa de ' + $App.Editor + '.') }
        else { [void]$partes.Add('Programa instalado en este PC.') }
    }
    $c = ([string]$App.CarpetaRaw).ToLower()
    if ($c.Contains('windowsapps')) { [void]$partes.Add('Queda dentro de la carpeta de apps de Windows.') }
    elseif ($c.Contains('program files')) { [void]$partes.Add('Instalado en Archivos de programa.') }
    elseif ($c.Contains('appdata')) { [void]$partes.Add('Instalado solo para tu usuario, en tu carpeta personal.') }
    elseif ($App.CarpetaRaw -ne '') { [void]$partes.Add('Instalado en ' + $App.CarpetaRaw + '.') }
    if ($App.Version -ne '') { [void]$partes.Add('Version ' + $App.Version + '.') }
    if ($App.TamDisco -ge 0) { [void]$partes.Add('Ocupa ' + (Format-Tamano $App.TamDisco) + ' en el disco.') }
    if ($App.Sistema) { [void]$partes.Add('Es parte de Windows o un driver: no se puede borrar desde aquí.') }
    [void]$partes.Add('No hay una descripcion registrada de para que sirve.')
    return ($partes -join ' ')
}

# =====================================================================
#  VENTANA
# =====================================================================
$esAdmin = Test-EsAdmin
# ---------------------------------------------------------------------
#  Colores del tema (azul oscuro con letra clara)
# ---------------------------------------------------------------------
# Fondo azul marino (el de siempre) con ambar como color de accion.
$C_FONDO = [System.Drawing.Color]::FromArgb(10, 15, 25)
$C_FONDO1 = [System.Drawing.Color]::FromArgb(4, 7, 14)
$C_FONDO2 = [System.Drawing.Color]::FromArgb(11, 18, 30)
$C_PANEL = [System.Drawing.Color]::FromArgb(15, 25, 42)
$C_CAMPO = [System.Drawing.Color]::FromArgb(21, 34, 55)
$C_TEXTO = [System.Drawing.Color]::FromArgb(238, 243, 250)
$C_TEXTO2 = [System.Drawing.Color]::FromArgb(188, 203, 224)
$C_TEXTO3 = [System.Drawing.Color]::FromArgb(150, 167, 193)
$C_LINEA = [System.Drawing.Color]::FromArgb(31, 47, 72)
$C_LINEA2 = [System.Drawing.Color]::FromArgb(52, 74, 108)
$C_SEL = [System.Drawing.Color]::FromArgb(24, 46, 68)
$C_ACENTO = [System.Drawing.Color]::FromArgb(72, 201, 190)
$C_ACENTO2 = [System.Drawing.Color]::FromArgb(56, 172, 164)
$C_ACENTO3 = [System.Drawing.Color]::FromArgb(32, 108, 106)
# Filas parejas: el mismo tono que el fondo de la tabla, sin cebra.
$C_FILA = [System.Drawing.Color]::FromArgb(14, 22, 35)
$C_FILA2 = [System.Drawing.Color]::FromArgb(14, 22, 35)
$C_ROJO = [System.Drawing.Color]::FromArgb(230, 100, 92)
$C_ROJO2 = [System.Drawing.Color]::FromArgb(244, 138, 128)
$C_VERDE = [System.Drawing.Color]::FromArgb(86, 200, 150)
$C_VERDE2 = [System.Drawing.Color]::FromArgb(120, 225, 180)
$C_BLANCO = [System.Drawing.Color]::FromArgb(246, 250, 255)
$C_NARANJO = [System.Drawing.Color]::FromArgb(230, 170, 96)
$C_GRIS = [System.Drawing.Color]::FromArgb(140, 158, 184)
$C_CIAN = [System.Drawing.Color]::FromArgb(86, 190, 205)

function Set-BotonOscuro {
    param($Boton)
    if ($null -eq $Boton) { return }
    $Boton.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $Boton.UseVisualStyleBackColor = $false
    $Boton.BackColor = $C_CAMPO
    $Boton.ForeColor = $C_TEXTO
    $Boton.Cursor = [System.Windows.Forms.Cursors]::Hand
    $Boton.FlatAppearance.BorderColor = $C_LINEA
    $Boton.FlatAppearance.BorderSize = 1
    $Boton.FlatAppearance.MouseOverBackColor = $C_HOVER
    $Boton.FlatAppearance.MouseDownBackColor = $C_SEL
}

function Set-BotonAcento {
    param($Boton, [int]$Tam = 0)
    if ($null -eq $Boton) { return }
    $Boton.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $Boton.UseVisualStyleBackColor = $false
    $Boton.BackColor = $C_ACENTO
    $Boton.ForeColor = $C_FONDO
    $Boton.Cursor = [System.Windows.Forms.Cursors]::Hand
    $Boton.FlatAppearance.BorderSize = 0
    $Boton.FlatAppearance.MouseOverBackColor = $C_ACENTO2
    $Boton.FlatAppearance.MouseDownBackColor = $C_ACENTO3
    if ($Tam -gt 0) {
        $Boton.Font = New-Object System.Drawing.Font('Segoe UI', $Tam, [System.Drawing.FontStyle]::Bold)
    }
}

function Aplicar-Tema {
    $form.BackColor = $C_FONDO
    $tabla.BackColor = $C_FONDO
    $panelTop.BackColor = $C_FONDO
    $panelBottom.BackColor = $C_FONDO
    $panelDetalle.BackColor = $C_PANEL
    $lblFiltro.ForeColor = $C_TEXTO2
    $lblOrden.ForeColor = $C_TEXTO2
    $lblEstado.ForeColor = $C_TEXTO2
    $lblDetalleTitulo.ForeColor = $C_TEXTO
    $lblDetalleTexto.ForeColor = $C_TEXTO2
    $txtFiltro.BackColor = $C_CAMPO
    $txtFiltro.ForeColor = $C_TEXTO
    $txtFiltro.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $cmbOrden.BackColor = $C_CAMPO
    $cmbOrden.ForeColor = $C_TEXTO
    $cmbOrden.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    Set-BotonOscuro $btnRefrescar
    Set-BotonOscuro $btnTamanos
    Set-BotonOscuro $btnRegistro
    Set-BotonOscuro $btnChequeo
    Set-BotonOscuro $btnAplicar
    Set-BotonOscuro $btnSalir
    Set-BotonAcento $btnAplicar 9.5
    $grid.BackgroundColor = $C_FILA
    $grid.GridColor = $C_LINEA
    $grid.EnableHeadersVisualStyles = $false
    $grid.ColumnHeadersDefaultCellStyle.BackColor = $C_PANEL
    $grid.ColumnHeadersDefaultCellStyle.ForeColor = $C_TEXTO2
    $grid.ColumnHeadersDefaultCellStyle.SelectionBackColor = $C_PANEL
    $grid.ColumnHeadersDefaultCellStyle.SelectionForeColor = $C_TEXTO2
    $grid.RowHeadersDefaultCellStyle.BackColor = $C_PANEL
    $grid.DefaultCellStyle.BackColor = $C_FILA
    $grid.DefaultCellStyle.ForeColor = $C_TEXTO
    $grid.DefaultCellStyle.SelectionBackColor = $C_SEL
    $grid.DefaultCellStyle.SelectionForeColor = $C_BLANCO
    $grid.BackgroundColor = $C_FILA
    $grid.GridColor = $C_LINEA
}

function Set-TemaControl {
    param($C)
    if ($null -eq $C) { return }
    if ($C -is [System.Windows.Forms.Label]) {
        $C.ForeColor = $C_TEXTO
    } elseif ($C -is [System.Windows.Forms.TextBox]) {
        $C.BackColor = $C_CAMPO
        $C.ForeColor = $C_TEXTO
        $C.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    } elseif ($C -is [System.Windows.Forms.Button]) {
        Set-BotonOscuro $C
    } elseif ($C -is [System.Windows.Forms.Panel]) {
        $C.BackColor = $C_FONDO
    } elseif ($C -is [System.Windows.Forms.TableLayoutPanel]) {
        $C.BackColor = $C_FONDO
    }
    if ($C.HasChildren) {
        foreach ($h in $C.Controls) { Set-TemaControl $h }
    }
}

function Set-TemaDialogo {
    param($F)
    $F.BackColor = $C_FONDO
    $F.ForeColor = $C_TEXTO
    foreach ($c in $F.Controls) { Set-TemaControl $c }
}

$script:Abierta = $null
$script:GlyphAbierto = [string][char]0xE70D
$script:GlyphCerrado = [string][char]0xE76C

$script:CacheIconos = @{}
# Extrae el icono de un programa al tamano pedido (no el de 32 px estirado).
$script:IconosHD = $false
try {
    Add-Type -Namespace Marea -Name Iconos -ReferencedAssemblies System.Drawing -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)]
private static extern uint PrivateExtractIcons(string file, int index, int cx, int cy, System.IntPtr[] icons, uint[] ids, uint n, uint flags);
[System.Runtime.InteropServices.DllImport("user32.dll")]
private static extern bool DestroyIcon(System.IntPtr h);
public static System.Drawing.Bitmap Sacar(string file, int size) {
    System.IntPtr[] h = new System.IntPtr[1];
    uint[] id = new uint[1];
    uint n = PrivateExtractIcons(file, 0, size, size, h, id, 1, 0);
    if (n == 0 || n == 0xFFFFFFFF || h[0] == System.IntPtr.Zero) return null;
    try {
        using (System.Drawing.Icon ic = System.Drawing.Icon.FromHandle(h[0])) { return ic.ToBitmap(); }
    } finally { DestroyIcon(h[0]); }
}
'@
    $script:IconosHD = $true
} catch { $script:IconosHD = $false }

function Get-IconoHD {
    param([string]$Ruta, [int]$Tam = 64)
    if ([string]::IsNullOrWhiteSpace($Ruta)) { return $null }
    if (-not (Test-Path -LiteralPath $Ruta -PathType Leaf)) { return $null }
    if ($script:IconosHD) {
        try { $b = [Marea.Iconos]::Sacar($Ruta, $Tam); if ($null -ne $b) { return $b } } catch { }
    }
    try {
        $ic = [System.Drawing.Icon]::ExtractAssociatedIcon($Ruta)
        if ($null -ne $ic) { $b = $ic.ToBitmap(); $ic.Dispose(); return $b }
    } catch { }
    return $null
}

function Get-IconoLista {
    param($App)
    $ruta = ''
    try { $ruta = [string]$App.RutaExe } catch { $ruta = '' }
    if ([string]::IsNullOrWhiteSpace($ruta)) { return $null }
    if ($script:CacheIconos.ContainsKey($ruta)) { return $script:CacheIconos[$ruta] }
    $img = $null
    try {
        if (Test-Path -LiteralPath $ruta -PathType Leaf) {
            $img = Get-IconoHD $ruta 64
        }
    } catch { $img = $null }
    $script:CacheIconos[$ruta] = $img
    return $img
}

# ---------------------------------------------------------------------
#  Icono propio de una app instalada (para la ventana de la ficha).
# ---------------------------------------------------------------------
function Get-IconoDeApp {
    param($App)
    if ($null -eq $App) { return $null }
    $ruta = ''
    try { $ruta = [string]$App.RutaExe } catch { $ruta = '' }
    if ([string]::IsNullOrWhiteSpace($ruta)) {
        try {
            $carpeta = [string]$App.CarpetaRaw
            if (-not [string]::IsNullOrWhiteSpace($carpeta) -and (Test-Path -LiteralPath $carpeta)) {
                $primerExe = Get-ChildItem -LiteralPath $carpeta -Filter '*.exe' -File -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($null -ne $primerExe) { $ruta = [string]$primerExe.FullName }
            }
        } catch { }
    }
    if ([string]::IsNullOrWhiteSpace($ruta)) { return $null }
    if (-not (Test-Path -LiteralPath $ruta -PathType Leaf)) { return $null }
    try { return [System.Drawing.Icon]::ExtractAssociatedIcon($ruta) } catch { return $null }
}

# ---------------------------------------------------------------------
#  Crea el acceso directo del escritorio la primera vez que se abre.
# ---------------------------------------------------------------------
function New-AccesoDirecto {
    try {
        if ([string]::IsNullOrWhiteSpace($script:RutaPs1)) { return }
        $escritorio = ''
        try { $escritorio = [Environment]::GetFolderPath('Desktop') } catch { $escritorio = '' }
        if ([string]::IsNullOrWhiteSpace($escritorio)) { return }
        $destino = Join-Path $escritorio 'Marea.lnk'
        $lanzador = ''
        try { $lanzador = Join-Path $script:CarpetaApp 'Marea.vbs' } catch { $lanzador = '' }
        if ($script:SoyExe) { $lanzador = [string]$script:RutaPs1 }
        if ($script:Lanzador -ne '') { $lanzador = $script:Lanzador }
        $wsh = New-Object -ComObject WScript.Shell
        if (Test-Path -LiteralPath $destino) {
            try {
                $previo = $wsh.CreateShortcut($destino)
                if ([string]$previo.TargetPath -eq $lanzador) { return }
            } catch { }
        }
        $acceso = $wsh.CreateShortcut($destino)
        if (-not [string]::IsNullOrWhiteSpace($lanzador) -and (Test-Path -LiteralPath $lanzador)) {
            $acceso.TargetPath = $lanzador
        } else {
            $acceso.TargetPath = 'powershell.exe'
            $acceso.Arguments = '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $script:RutaPs1 + '"'
        }
        if (-not [string]::IsNullOrWhiteSpace($script:CarpetaApp)) { $acceso.WorkingDirectory = $script:CarpetaApp }
        if (-not [string]::IsNullOrWhiteSpace($script:RutaIcono)) { $acceso.IconLocation = $script:RutaIcono }
        $acceso.Description = 'Marea - revisa y limpia las apps de tu PC'
        $acceso.WindowStyle = 1
        $acceso.Save()
    } catch { }
}


# =====================================================================
#  Pestanas laterales y vistas nuevas (Update, Boost, Tools, Game Center)
# =====================================================================
$C_LATERAL = [System.Drawing.Color]::FromArgb(5, 9, 16)
$C_HOVER = [System.Drawing.Color]::FromArgb(18, 30, 50)
$C_FUENTE_ICONO = 'Segoe MDL2 Assets'

$script:Vistas = @(
    @{ Id = 'home';    Titulo = 'Inicio';      Sub = 'Que hace Marea';        Icono = [string][char]0xE80F },
    @{ Id = 'update';  Titulo = 'Actualizaciones';  Sub = 'Drivers que faltan';      Icono = [string][char]0xE895 },
    @{ Id = 'drivers'; Titulo = 'Controladores'; Sub = 'Respaldo y faltantes';    Icono = [string][char]0xE772 },
    @{ Id = 'reparar'; Titulo = 'Reparar'; Sub = 'Soluciones de un clic';    Icono = [string][char]0xE90F },
    @{ Id = 'aligerar'; Titulo = 'Aligerar Windows'; Sub = 'Quitar lo que sobra';  Icono = [string][char]0xE7B8 },
    @{ Id = 'boost';  Titulo = 'Limpieza';       Sub = 'Liberar espacio y RAM'; Icono = [string][char]0xE945 },
    @{ Id = 'tools';  Titulo = 'Aplicaciones';       Sub = 'Borrar u optimizar';    Icono = [string][char]0xE71D },
    @{ Id = 'games';  Titulo = 'Juegos'; Sub = 'Juegos instalados';     Icono = [string][char]0xE7FC },
    @{ Id = 'ajustes'; Titulo = 'Ajustes';    Sub = 'Idioma y opciones';     Icono = [string][char]0xE713 }
)
$script:ItemsLateral = @{}
$script:PanelesVistas = @{}
$script:VistaActual = ''
$script:Cargada = @{}
$script:Cargando = $false
$script:Trabajo = $null
$script:Reloj = $null
$script:Barrido = $null
$script:BarridoPaso = 0

# ---------------------------------------------------------------------
function Add-Fila {
    param($Tabla, [string]$Tipo, [int]$Alto)
    $r = New-Object System.Windows.Forms.RowStyle
    if ($Tipo -eq 'pct') { $r.SizeType = [System.Windows.Forms.SizeType]::Percent }
    else { $r.SizeType = [System.Windows.Forms.SizeType]::Absolute }
    $r.Height = $Alto
    [void]$Tabla.RowStyles.Add($r)
}

function Add-Columna {
    param($Tabla, [string]$Tipo, [int]$Ancho)
    $c = New-Object System.Windows.Forms.ColumnStyle
    if ($Tipo -eq 'pct') { $c.SizeType = [System.Windows.Forms.SizeType]::Percent }
    else { $c.SizeType = [System.Windows.Forms.SizeType]::Absolute }
    $c.Width = $Ancho
    [void]$Tabla.ColumnStyles.Add($c)
}

function Set-Degradado {
    param($Control, $ColorA, $ColorB)
    $a = $ColorA
    $b = $ColorB
    $accion = {
        param($o, $e)
        try {
            $g = $e.Graphics
            if ($null -eq $g) { return }
            $r = New-Object System.Drawing.Rectangle(0, 0, $o.Width, $o.Height)
            if ($r.Width -le 0 -or $r.Height -le 0) { return }
            $br = New-Object System.Drawing.Drawing2D.LinearGradientBrush($r, $a, $b, [System.Drawing.Drawing2D.LinearGradientMode]::Vertical)
            $g.FillRectangle($br, $r)
            $br.Dispose()
        } catch { }
    }
    $Control.add_Paint($accion)
}

function Set-BordeTarjeta {
    param($Control, $Color)
    $c = $Color
    $accion = {
        param($o, $e)
        try {
            $g = $e.Graphics
            if ($null -eq $g) { return }
            $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $l = New-Object System.Drawing.Pen($c, 1)
            $g.DrawRectangle($l, 0, 0, ($o.Width - 1), ($o.Height - 1))
            $l.Dispose()
            $luz = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(40, 255, 255, 255), 1)
            $g.DrawLine($luz, 1, 1, ($o.Width - 2), 1)
            $luz.Dispose()
        } catch { }
    }
    $Control.add_Paint($accion)
}

function New-Grilla {
    $g = New-Object System.Windows.Forms.DataGridView
    $g.Dock = [System.Windows.Forms.DockStyle]::Fill
    $g.BackgroundColor = $C_PANEL
    $g.BorderStyle = [System.Windows.Forms.BorderStyle]::None
    $g.CellBorderStyle = [System.Windows.Forms.DataGridViewCellBorderStyle]::SingleHorizontal
    $g.ColumnHeadersBorderStyle = [System.Windows.Forms.DataGridViewHeaderBorderStyle]::None
    $g.RowHeadersBorderStyle = [System.Windows.Forms.DataGridViewHeaderBorderStyle]::None
    $g.RowHeadersVisible = $false
    $g.AllowUserToAddRows = $false
    $g.AllowUserToDeleteRows = $false
    $g.AllowUserToResizeRows = $false
    $g.AllowUserToOrderColumns = $false
    $g.MultiSelect = $false
    $g.SelectionMode = [System.Windows.Forms.DataGridViewSelectionMode]::FullRowSelect
    $g.RowTemplate.Height = $script:AltoFila
    $g.ColumnHeadersHeight = 40
    $g.EnableHeadersVisualStyles = $false
    $g.BackgroundColor = $C_FILA
    $g.ColumnHeadersDefaultCellStyle.BackColor = $C_PANEL
    $g.ColumnHeadersDefaultCellStyle.ForeColor = $C_TEXTO2
    $g.ColumnHeadersDefaultCellStyle.Font = New-Object System.Drawing.Font('Segoe UI', 8.25, [System.Drawing.FontStyle]::Bold)
    $g.ColumnHeadersDefaultCellStyle.Padding = New-Object System.Windows.Forms.Padding(4, 0, 4, 0)
    $g.ColumnHeadersDefaultCellStyle.SelectionBackColor = $C_PANEL
    $g.ColumnHeadersDefaultCellStyle.SelectionForeColor = $C_TEXTO2
    $g.DefaultCellStyle.BackColor = $C_FILA
    $g.DefaultCellStyle.ForeColor = $C_TEXTO
    $g.DefaultCellStyle.SelectionBackColor = $C_SEL
    $g.DefaultCellStyle.SelectionForeColor = $C_BLANCO
    $g.DefaultCellStyle.Font = New-Object System.Drawing.Font('Segoe UI', 9.75)
    $g.DefaultCellStyle.Padding = New-Object System.Windows.Forms.Padding(6, 0, 6, 0)
    $g.GridColor = $C_LINEA
    $g.AlternatingRowsDefaultCellStyle.BackColor = $C_FILA
    return $g
}

$script:BarrasTexto = New-Object System.Collections.ArrayList

# ---------------------------------------------------------------------
#  Barra fina y oscura para las cajas de texto largas (chequeo, confirmar,
#  resumen). Tapa la barra blanca nativa.
# ---------------------------------------------------------------------
function New-BarraTexto {
    param($Texto)
    $barra = New-Object System.Windows.Forms.Panel
    $barra.BackColor = $C_FONDO
    $barra.Width = [int]([System.Windows.Forms.SystemInformation]::VerticalScrollBarWidth + 4)
    $barra.Tag = @{ Texto = $Texto; Arrastrando = $false; Grab = 0 }
    [void]$script:BarrasTexto.Add($barra)

    $pintar = {
        param($o, $e)
        try {
            $g = $e.Graphics
            if ($null -eq $g) { return }
            $d = $o.Tag
            if ($null -eq $d) { return }
            $t = $d.Texto
            if ($null -eq $t) { return }
            $alto = [int]$o.ClientSize.Height
            $ancho = [int]$o.ClientSize.Width
            if ($alto -lt 24) { return }
            $vis = [Math]::Max(1, [int]($alto / 18))
            $lineas = [int][Marea.Nativa]::SendMessage($t.Handle, 0x00BA, [IntPtr]::Zero, [IntPtr]::Zero)
            $primera = [int][Marea.Nativa]::SendMessage($t.Handle, 0x00CE, [IntPtr]::Zero, [IntPtr]::Zero)
            if ($lineas -le $vis) { return }
            $hPulgar = [int](($alto * $vis) / $lineas)
            if ($hPulgar -lt 30) { $hPulgar = 30 }
            if ($primera -lt 0) { $primera = 0 }
            $maxP = $lineas - $vis
            if ($primera -gt $maxP) { $primera = $maxP }
            $yP = [int]((($alto - $hPulgar) * $primera) / [Math]::Max(1, $maxP))
            $pincel = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(58, 82, 116))
            $g.FillRectangle($pincel, [int](($ancho - 6) / 2), $yP, 6, $hPulgar)
            $pincel.Dispose()
        } catch { }
    }
    $barra.add_Paint($pintar)

    $bajar = {
        param($o, $e)
        try {
            $d = $o.Tag
            $t = $d.Texto
            $alto = [int]$o.ClientSize.Height
            $vis = [Math]::Max(1, [int]($alto / 18))
            $lineas = [int][Marea.Nativa]::SendMessage($t.Handle, 0x00BA, [IntPtr]::Zero, [IntPtr]::Zero)
            $primera = [int][Marea.Nativa]::SendMessage($t.Handle, 0x00CE, [IntPtr]::Zero, [IntPtr]::Zero)
            $hPulgar = [int](($alto * $vis) / [Math]::Max(1, $lineas))
            if ($hPulgar -lt 30) { $hPulgar = 30 }
            $maxP = [Math]::Max(1, $lineas - $vis)
            $yP = [int]((($alto - $hPulgar) * $primera) / $maxP)
            if ($e.Y -ge $yP -and $e.Y -le ($yP + $hPulgar)) { $d.Grab = [int]($e.Y - $yP) }
            else { $d.Grab = [int]($hPulgar / 2) }
            $d.Arrastrando = $true
            $o.Invalidate()
        } catch { }
    }
    $barra.add_MouseDown($bajar)

    $mover = {
        param($o, $e)
        try {
            $d = $o.Tag
            if (-not $d.Arrastrando) { return }
            $t = $d.Texto
            $alto = [int]$o.ClientSize.Height
            $vis = [Math]::Max(1, [int]($alto / 18))
            $lineas = [int][Marea.Nativa]::SendMessage($t.Handle, 0x00BA, [IntPtr]::Zero, [IntPtr]::Zero)
            $hPulgar = [int](($alto * $vis) / [Math]::Max(1, $lineas))
            if ($hPulgar -lt 30) { $hPulgar = 30 }
            $maxY = [Math]::Max(1, $alto - $hPulgar)
            $y = [int]$e.Y - [int]$d.Grab
            if ($y -lt 0) { $y = 0 }
            if ($y -gt $maxY) { $y = $maxY }
            $primera = [int][Marea.Nativa]::SendMessage($t.Handle, 0x00CE, [IntPtr]::Zero, [IntPtr]::Zero)
            $maxP = [Math]::Max(1, $lineas - $vis)
            $objetivo = [int](($y * $maxP) / $maxY)
            $delta = $objetivo - $primera
            if ($delta -ne 0) { [void][Marea.Nativa]::SendMessage($t.Handle, 0x00B6, [IntPtr]::Zero, [IntPtr]$delta) }
            $o.Invalidate()
        } catch { }
    }
    $barra.add_MouseMove($mover)

    $soltar = {
        param($o, $e)
        try { $o.Tag.Arrastrando = $false; $o.Invalidate() } catch { }
    }
    $barra.add_MouseUp($soltar)

    $rueda = {
        param($o, $e)
        try {
            foreach ($b in $script:BarrasTexto) {
                $d = $b.Tag
                if ($null -ne $d -and [object]::ReferenceEquals($d.Texto, $o)) { $b.Invalidate(); break }
            }
        } catch { }
    }
    $Texto.add_MouseWheel($rueda)
    $Texto.add_KeyUp($rueda)
    return $barra
}

function Add-TextoEnCaja {
    param($Padre, $Texto, [int]$Col, [int]$Fila)
    $caja = New-Object System.Windows.Forms.Panel
    $caja.Dock = [System.Windows.Forms.DockStyle]::Fill
    $caja.BackColor = $C_FONDO
    $Texto.Dock = [System.Windows.Forms.DockStyle]::Fill
    $caja.Controls.Add($Texto)
    $barra = New-BarraTexto $Texto
    $caja.Controls.Add($barra)
    $barra.BringToFront()
    $caja.Tag = $barra
    $reubicar = {
        param($o, $e)
        try {
            $b = $o.Tag
            if ($null -eq $b) { return }
            $b.Height = [int]$o.ClientSize.Height
            $b.Location = New-Object System.Drawing.Point(([int]$o.ClientSize.Width - [int]$b.Width), 0)
        } catch { }
    }
    $caja.add_Resize($reubicar)
    [void]$Padre.Controls.Add($caja, $Col, $Fila)
    & $reubicar $caja $null
}

function Add-BarraTextoEn {
    param($Padre, $Texto, [int]$X, [int]$Y, [int]$Alto)
    $barra = New-BarraTexto $Texto
    $barra.Height = $Alto
    $barra.Location = New-Object System.Drawing.Point($X, $Y)
    $Padre.Controls.Add($barra)
    $barra.BringToFront()
}

$script:Barras = New-Object System.Collections.ArrayList

# ---------------------------------------------------------------------
#  Barra de scroll propia: tapa la barra blanca de Windows con una fina
#  y oscura. La nativa sigue ahi abajo (asi la rueda del mouse anda).
# ---------------------------------------------------------------------
function Add-GrillaConBarra {
    param($Padre, $Grilla, [int]$Col, [int]$Fila, [int]$Margen = 0)
    $caja = New-Object System.Windows.Forms.Panel
    $caja.Dock = [System.Windows.Forms.DockStyle]::Fill
    $caja.BackColor = $C_FONDO
    if ($Margen -gt 0) {
        $caja.Padding = New-Object System.Windows.Forms.Padding($Margen, 0, $Margen, 0)
    }
    $Grilla.Dock = [System.Windows.Forms.DockStyle]::Fill
    # Sin barra nativa: la nuestra es la unica y es oscura.
    try { $Grilla.ScrollBars = [System.Windows.Forms.ScrollBars]::None } catch { }
    $caja.Controls.Add($Grilla)

    $barra = New-Object System.Windows.Forms.Panel
    $barra.BackColor = $C_FONDO
    $barra.Width = 14
    $barra.Dock = [System.Windows.Forms.DockStyle]::Right
    $barra.Tag = @{ Grilla = $Grilla; Arrastrando = $false; Grab = 0; Encima = $false }
    $caja.Controls.Add($barra)
    [void]$script:Barras.Add($barra)

    $pintar = {
        param($o, $e)
        try {
            $g = $e.Graphics
            if ($null -eq $g) { return }
            $d = $o.Tag
            if ($null -eq $d) { return }
            $gr = $d.Grilla
            if ($null -eq $gr) { return }
            $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $alto = [int]$o.ClientSize.Height
            $ancho = [int]$o.ClientSize.Width
            if ($alto -lt 24) { return }
            $filas = [int]$gr.RowCount
            $vis = 0
            try { $vis = [int]$gr.DisplayedRowCount($true) } catch { $vis = 0 }
            if ($filas -le 0 -or $vis -le 0 -or $filas -le $vis) { return }
            $hPulgar = [int](($alto * $vis) / $filas)
            if ($hPulgar -lt 34) { $hPulgar = 34 }
            if ($hPulgar -gt $alto) { $hPulgar = $alto }
            $primera = 0
            try { $primera = [int]$gr.FirstDisplayedScrollingRowIndex } catch { $primera = 0 }
            if ($primera -lt 0) { $primera = 0 }
            $maxPrimera = $filas - $vis
            if ($maxPrimera -lt 1) { $maxPrimera = 1 }
            if ($primera -gt $maxPrimera) { $primera = $maxPrimera }
            $yPulgar = [int]((($alto - $hPulgar) * $primera) / $maxPrimera)
            $col = [System.Drawing.Color]::FromArgb(58, 82, 116)
            if ($d.Encima -or $d.Arrastrando) { $col = $C_ACENTO }
            $pincel = New-Object System.Drawing.SolidBrush($col)
            $g.FillRectangle($pincel, [int](($ancho - 6) / 2), $yPulgar, 6, $hPulgar)
            $pincel.Dispose()
        } catch { }
    }
    $barra.add_Paint($pintar)

    $bajar = {
        param($o, $e)
        try {
            $d = $o.Tag
            $gr = $d.Grilla
            $filas = [int]$gr.RowCount
            $vis = 0
            try { $vis = [int]$gr.DisplayedRowCount($true) } catch { $vis = 0 }
            if ($filas -le $vis) { return }
            $alto = [int]$o.ClientSize.Height
            $hPulgar = [int](($alto * $vis) / $filas)
            if ($hPulgar -lt 34) { $hPulgar = 34 }
            $primera = 0
            try { $primera = [int]$gr.FirstDisplayedScrollingRowIndex } catch { $primera = 0 }
            if ($primera -lt 0) { $primera = 0 }
            $maxPrimera = [Math]::Max(1, $filas - $vis)
            $yPulgar = [int]((($alto - $hPulgar) * $primera) / $maxPrimera)
            if ($e.Y -ge $yPulgar -and $e.Y -le ($yPulgar + $hPulgar)) {
                $d.Grab = [int]($e.Y - $yPulgar)
            } else {
                $d.Grab = [int]($hPulgar / 2)
            }
            $d.Arrastrando = $true
            $y = [int]$e.Y - [int]$d.Grab
            $maxY = [Math]::Max(1, $alto - $hPulgar)
            if ($y -lt 0) { $y = 0 }
            if ($y -gt $maxY) { $y = $maxY }
            $nueva = [int](($y * $maxPrimera) / $maxY)
            try { $gr.FirstDisplayedScrollingRowIndex = $nueva } catch { }
            $o.Invalidate()
        } catch { }
    }
    $barra.add_MouseDown($bajar)

    $mover = {
        param($o, $e)
        try {
            $d = $o.Tag
            if (-not $d.Arrastrando) { return }
            $gr = $d.Grilla
            $filas = [int]$gr.RowCount
            $vis = 0
            try { $vis = [int]$gr.DisplayedRowCount($true) } catch { $vis = 0 }
            if ($filas -le $vis) { return }
            $alto = [int]$o.ClientSize.Height
            $hPulgar = [int](($alto * $vis) / $filas)
            if ($hPulgar -lt 34) { $hPulgar = 34 }
            $y = [int]$e.Y - [int]$d.Grab
            $maxY = [Math]::Max(1, $alto - $hPulgar)
            if ($y -lt 0) { $y = 0 }
            if ($y -gt $maxY) { $y = $maxY }
            $maxPrimera = [Math]::Max(0, $filas - $vis)
            $nueva = [int](($y * $maxPrimera) / $maxY)
            try { $gr.FirstDisplayedScrollingRowIndex = $nueva } catch { }
            $o.Invalidate()
        } catch { }
    }
    $barra.add_MouseMove($mover)

    $soltar = {
        param($o, $e)
        try { $o.Tag.Arrastrando = $false; $o.Invalidate() } catch { }
    }
    $barra.add_MouseUp($soltar)
    $barra.add_MouseEnter({
        param($o, $e)
        try { $o.Tag.Encima = $true; $o.Invalidate() } catch { }
    })
    $barra.add_MouseLeave({
        param($o, $e)
        try { $o.Tag.Encima = $false; $o.Invalidate() } catch { }
    })

    $actualizar = {
        param($o, $e)
        try {
            foreach ($b in $script:Barras) {
                $d = $b.Tag
                if ($null -eq $d) { continue }
                if ([object]::ReferenceEquals($d.Grilla, $o)) { $b.Invalidate(); break }
            }
        } catch { }
    }
    $Grilla.add_Scroll($actualizar)
    $Grilla.add_RowsAdded($actualizar)
    $Grilla.add_RowsRemoved($actualizar)
    $Grilla.add_Resize($actualizar)

    $rueda = {
        param($o, $e)
        try {
            if ($null -eq $o -or $o.RowCount -le 0) { return }
            $pasos = [int]($e.Delta / 120)
            if ($pasos -eq 0) { return }
            $primera = 0
            try { $primera = [int]$o.FirstDisplayedScrollingRowIndex } catch { $primera = 0 }
            if ($primera -lt 0) { $primera = 0 }
            $nueva = $primera - ($pasos * 2)
            if ($nueva -lt 0) { $nueva = 0 }
            if ($nueva -gt ($o.RowCount - 1)) { $nueva = $o.RowCount - 1 }
            try { $o.FirstDisplayedScrollingRowIndex = $nueva } catch { }
            & $actualizar $o $null
        } catch { }
    }
    $Grilla.add_MouseWheel($rueda)

    [void]$Padre.Controls.Add($caja, $Col, $Fila)
}

# ---------------------------------------------------------------------
#  Ventana con todo lo optimizable. Nada viene marcado.
# ---------------------------------------------------------------------
function Restaurar-Arranques {
    $lineas = @()
    try { $lineas = @(Get-Content -LiteralPath $script:RutaArranques -Encoding UTF8 -ErrorAction Stop | Where-Object { $_ -like '*|*' } | Select-Object -Unique) } catch { }
    if ($lineas.Count -eq 0) {
        [void][System.Windows.Forms.MessageBox]::Show('No hay arranques desactivados por Marea.', 'Marea')
        return
    }
    $nombres = @($lineas | ForEach-Object { '  - ' + $_.Split('|', 2)[1] }) -join "`r`n"
    $r = [System.Windows.Forms.MessageBox]::Show(("Volver a activar el arranque con Windows de:`r`n`r`n" + $nombres), 'Marea', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
    if ($r -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    $pendientes = @()
    foreach ($l in $lineas) {
        $x = $l.Split('|', 2)
        try { Set-EstadoArranque $x[0] $x[1] $true } catch { $pendientes += $l }
    }
    [IO.File]::WriteAllLines($script:RutaArranques, [string[]]$pendientes)
    $msg = 'Listo, arranques reactivados.'
    if ($pendientes.Count -gt 0) { $msg = 'No pude reactivar ' + $pendientes.Count + ' entrada(s).' }
    [void][System.Windows.Forms.MessageBox]::Show($msg, 'Marea')
}

function Mostrar-Optimizables {
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = 'Que se puede optimizar'
    $dlg.ClientSize = New-Object System.Drawing.Size(860, 520)
    $dlg.MinimumSize = New-Object System.Drawing.Size(720, 420)
    $dlg.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
    $dlg.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)

    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = 'Marque lo que desea optimizar. No se desinstala ni se borra nada; el arranque puede reactivarse.'
    $lbl.Location = New-Object System.Drawing.Point(20, 16)
    $lbl.Size = New-Object System.Drawing.Size(820, 40)
    $lbl.Anchor = 'Top, Left, Right'

    $g = New-Grilla
    $g.Dock = [System.Windows.Forms.DockStyle]::None
    $g.Location = New-Object System.Drawing.Point(20, 62)
    $g.Size = New-Object System.Drawing.Size(820, 390)
    $g.Anchor = 'Top, Bottom, Left, Right'
    $cm = New-Object System.Windows.Forms.DataGridViewCheckBoxColumn
    $cm.Name = 'Marca'
    $cm.HeaderText = ''
    $cm.Width = 48
    [void]$g.Columns.Add($cm)
    foreach ($def in @(@('Nombre', 'Programa', 250), @('Tipo', 'Tipo', 160), @('Que', 'Que se haria', 300))) {
        $c = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
        $c.Name = $def[0]
        $c.HeaderText = $def[1]
        $c.Width = $def[2]
        $c.ReadOnly = $true
        [void]$g.Columns.Add($c)
    }
    $g.Columns['Que'].AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
    Add-CasillaOscura $g 'Marca' $C_VERDE
    $g.add_CurrentCellDirtyStateChanged({ param($o, $e) if ($o.IsCurrentCellDirty) { [void]$o.CommitEdit([System.Windows.Forms.DataGridViewDataErrorContexts]::Commit) } })

    $llenar = {
        $g.Rows.Clear()
        foreach ($p in @(Get-PlanesOptimizacion $script:Apps)) {
            $i = $g.Rows.Add($false, $p.Nombre, $p.Tipo, $p.Texto)
            $g.Rows[$i].Tag = $p
        }
    }

    $bOk = New-Boton 'Optimizar marcadas' 180
    $bOk.Location = New-Object System.Drawing.Point(660, 468)
    $bOk.Anchor = 'Bottom, Right'
    $bRes = New-Boton 'Reactivar arranques' 170
    $bRes.Location = New-Object System.Drawing.Point(20, 468)
    $bRes.Anchor = 'Bottom, Left'
    $bNo = New-Boton 'Cerrar' 100
    $bNo.Location = New-Object System.Drawing.Point(548, 468)
    $bNo.Anchor = 'Bottom, Right'
    $bNo.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $dlg.CancelButton = $bNo

    $bRes.add_Click({ Restaurar-Arranques; & $llenar })
    $bOk.add_Click({
        [void]$g.EndEdit()
        $elegidos = @($g.Rows | Where-Object { [bool]$_.Cells['Marca'].Value } | ForEach-Object { $_.Tag })
        if ($elegidos.Count -eq 0) {
            [void][System.Windows.Forms.MessageBox]::Show('No ha marcado nada.', 'Marea')
            return
        }
        $detalle = @($elegidos | Select-Object -First 15 | ForEach-Object { '  - ' + $_.Nombre + ': ' + $_.Texto }) -join "`r`n"
        if ($elegidos.Count -gt 15) { $detalle += "`r`n  ... y " + ($elegidos.Count - 15) + ' mas' }
        $pregunta = "Guarde su trabajo antes de continuar. Los programas en segundo plano se cierran a la fuerza.`r`n`r`n" + $detalle + "`r`n`r`n¿Desea continuar?"
        $r = [System.Windows.Forms.MessageBox]::Show($pregunta, 'Confirmar', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
        if ($r -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        $bOk.Enabled = $false
        $hecho = @()
        foreach ($p in $elegidos) {
            try { $hecho += ($p.Nombre + (Invoke-Optimizacion $p)) } catch { $hecho += ($p.Nombre + ': ' + $_.Exception.Message) }
        }
        [void][System.Windows.Forms.MessageBox]::Show(($hecho -join "`r`n"), 'Resultado')
        & $llenar
        $bOk.Enabled = $true
    })

    $dlg.Controls.AddRange([System.Windows.Forms.Control[]]@($lbl, $g, $bOk, $bRes, $bNo))
    $dlg.BackColor = $C_FONDO
    $dlg.ForeColor = $C_TEXTO
    Set-BotonAcento $bOk 9.5
    & $llenar
    [void]$dlg.ShowDialog($form)
    $dlg.Dispose()
}

function Add-BotonMedir {
    param($Panel, [scriptblock]$Accion, [int]$Y = 18)
    $btn = New-Boton (T 'Volver a medir') 156
    $btn.Size = New-Object System.Drawing.Size(156, 30)
    $btn.add_Click($Accion)
    $Panel.Controls.Add($btn)
    $ubica = {
        try {
            if ($null -eq $btn) { return }
            $btn.Location = New-Object System.Drawing.Point(([int]$Panel.Width - [int]$btn.Width - 28), $Y)
        } catch { }
    }.GetNewClosure()
    $Panel.add_Resize($ubica)
    $Panel.add_Layout($ubica)
    $btn.BringToFront()
    return $btn
}

function New-Encabezado {
    param([string]$Titulo, [string]$Bajada)
    $p = New-Object System.Windows.Forms.Panel
    $p.Dock = [System.Windows.Forms.DockStyle]::Fill
    $p.BackColor = $C_FONDO1
    $t = New-Object System.Windows.Forms.Label
    $t.Text = $Titulo
    $t.Font = New-Object System.Drawing.Font('Segoe UI Light', 24)
    $t.ForeColor = $C_TEXTO
    $t.AutoSize = $false
    $t.Location = New-Object System.Drawing.Point(34, 10)
    $t.Size = New-Object System.Drawing.Size(900, 44)
    $t.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $b = New-Object System.Windows.Forms.Label
    $b.Text = $Bajada
    $b.Font = New-Object System.Drawing.Font('Segoe UI', 9.75)
    $b.ForeColor = $C_TEXTO2
    $b.AutoSize = $false
    $b.Location = New-Object System.Drawing.Point(36, 54)
    $b.Size = New-Object System.Drawing.Size(860, 22)
    $b.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $p.Controls.Add($t)
    $p.Controls.Add($b)
    $linea = {
        param($o, $e)
        try {
            $g = $e.Graphics
            if ($null -eq $g) { return }
            $l = New-Object System.Drawing.Pen($C_LINEA, 1)
            $g.DrawLine($l, 34, ($o.Height - 1), ($o.Width - 34), ($o.Height - 1))
            $l.Dispose()
        } catch { }
    }
    $p.add_Paint($linea)
    return $p
}

function New-Boton {
    param([string]$Texto, [int]$Ancho = 150)
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Texto
    $b.Size = New-Object System.Drawing.Size($Ancho, 32)
    $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $b.UseVisualStyleBackColor = $false
    $b.BackColor = $C_CAMPO
    $b.ForeColor = $C_TEXTO
    $b.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    $b.FlatAppearance.BorderColor = $C_LINEA
    $b.FlatAppearance.BorderSize = 1
    $b.FlatAppearance.MouseOverBackColor = $C_HOVER
    $b.FlatAppearance.MouseDownBackColor = $C_SEL
    return $b
}

function New-BotonPrimario {
    param([string]$Texto, [int]$Ancho = 240, [int]$Alto = 52)
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Texto
    $b.Size = New-Object System.Drawing.Size($Ancho, $Alto)
    $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $b.UseVisualStyleBackColor = $false
    $b.BackColor = $C_ACENTO
    $b.ForeColor = $C_FONDO
    $b.Font = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    $b.FlatAppearance.BorderSize = 0
    $b.FlatAppearance.MouseOverBackColor = $C_ACENTO2
    $b.FlatAppearance.MouseDownBackColor = $C_ACENTO3
    return $b
}

function New-Nota {
    param([string]$Texto, [int]$Alto = 34)
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $Texto
    $l.Font = New-Object System.Drawing.Font('Segoe UI', 8.75)
    $l.ForeColor = $C_TEXTO2
    $l.AutoSize = $false
    $l.Location = New-Object System.Drawing.Point(34, 8)
    $l.Size = New-Object System.Drawing.Size(780, $Alto)
    $l.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    return $l
}

# ---------------------------------------------------------------------
#  Piezas oscuras: casillas, botones de celda y desplegables. Nada del
#  estilo gris/blanco de Windows.
# ---------------------------------------------------------------------
function Add-CasillaOscura {
    param($Grilla, [string]$Columna, $Color)
    if ($null -eq $Grilla) { return }
    $d = $Grilla.Tag
    if (-not ($d -is [hashtable])) { $d = @{}; $Grilla.Tag = $d }
    if (-not $d.ContainsKey('Casillas')) { $d['Casillas'] = @{} }
    $d['Casillas'][$Columna] = $Color
    if ($d.ContainsKey('HookCasilla')) { return }
    $d['HookCasilla'] = $true
    $Grilla.add_CellPainting({
        param($o, $e)
        try {
            if ($null -eq $e -or $null -eq $e.Graphics -or $e.RowIndex -lt 0) { return }
            $tag = $o.Tag
            if (-not ($tag -is [hashtable]) -or -not $tag.ContainsKey('Casillas')) { return }
            $mapa = $tag['Casillas']
            $nom = ''
            try { $nom = [string]$o.Columns[$e.ColumnIndex].Name } catch { $nom = '' }
            if (-not $mapa.ContainsKey($nom)) { return }
            $col = $mapa[$nom]
            $e.PaintBackground($e.ClipBounds, $true)
            $celda = $o.Rows[$e.RowIndex].Cells[$e.ColumnIndex]
            $marcado = $false
            try { if ($null -ne $celda.Value) { $marcado = [bool]$celda.Value } } catch { }
            $g = $e.Graphics
            $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $tam = 16
            $x = [int]($e.CellBounds.X + (($e.CellBounds.Width - $tam) / 2))
            $y = [int]($e.CellBounds.Y + (($e.CellBounds.Height - $tam) / 2))
            if ($marcado) {
                $suave = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(30, $col.R, $col.G, $col.B))
                $g.FillRectangle($suave, $e.CellBounds)
                $suave.Dispose()
                $br = New-Object System.Drawing.SolidBrush($col)
                $g.FillRectangle($br, $x, $y, $tam, $tam)
                $br.Dispose()
                $pl = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(255, 22, 18, 15), 2)
                $p1 = New-Object System.Drawing.Point(($x + 3), ($y + 8))
                $p2 = New-Object System.Drawing.Point(($x + 7), ($y + 12))
                $p3 = New-Object System.Drawing.Point(($x + 13), ($y + 4))
                $g.DrawLines($pl, @($p1, $p2, $p3))
                $pl.Dispose()
            } else {
                $bl = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(20, 255, 255, 255))
                $g.FillRectangle($bl, $x, $y, $tam, $tam)
                $bl.Dispose()
                $pl = New-Object System.Drawing.Pen($C_LINEA2, 1)
                $g.DrawRectangle($pl, $x, $y, ($tam - 1), ($tam - 1))
                $pl.Dispose()
            }
            $e.Handled = $true
        } catch { }
    })
}

function Aplicar-FondoFila {
    param($Grilla, [int]$Fila)
    try {
        if ($null -eq $Grilla -or $Fila -lt 0 -or $Fila -ge $Grilla.RowCount) { return }
        $r = $Grilla.Rows[$Fila]
        if ($null -eq $r) { return }
        $fondo = $C_FILA
        $abierta = $false
        try { $abierta = [object]::ReferenceEquals($r.Tag, $script:Abierta) } catch { $abierta = $false }
        if ($abierta) { $fondo = $C_SEL }
        $r.DefaultCellStyle.BackColor = $fondo
    } catch { }
}

function Add-HoverFila {
    param($Grilla)
    if ($null -eq $Grilla) { return }
    $d = $Grilla.Tag
    if (-not ($d -is [hashtable])) { $d = @{}; $Grilla.Tag = $d }
    if ($d.ContainsKey('HookHover')) { return }
    $d['HookHover'] = $true
    $d['Hover'] = -1
    $Grilla.add_CellMouseEnter({
        param($o, $e)
        try {
            if ($e.RowIndex -lt 0) { return }
            $tag = $o.Tag
            if (-not ($tag -is [hashtable])) { return }
            $prev = -1
            try { $prev = [int]$tag['Hover'] } catch { $prev = -1 }
            $tag['Hover'] = [int]$e.RowIndex
            if ($prev -ge 0 -and $prev -ne $e.RowIndex) { Aplicar-FondoFila $o $prev }
            $r = $o.Rows[$e.RowIndex]
            if ($null -ne $r) {
                $abierta = $false
                try { $abierta = [object]::ReferenceEquals($r.Tag, $script:Abierta) } catch { $abierta = $false }
                if (-not $abierta) { $r.DefaultCellStyle.BackColor = $C_HOVER }
            }
        } catch { }
    })
    $Grilla.add_CellMouseLeave({
        param($o, $e)
        try {
            if ($e.RowIndex -lt 0) { return }
            $tag = $o.Tag
            if ($tag -is [hashtable]) { $tag['Hover'] = -1 }
            Aplicar-FondoFila $o $e.RowIndex
        } catch { }
    })
}

function Add-BotonColumna {
    param($Grilla, [string]$Columna)
    if ($null -eq $Grilla) { return }
    $d = $Grilla.Tag
    if (-not ($d -is [hashtable])) { $d = @{}; $Grilla.Tag = $d }
    if (-not $d.ContainsKey('Botones')) { $d['Botones'] = @{} }
    $d['Botones'][$Columna] = $true
    if ($d.ContainsKey('HookBoton')) { return }
    $d['HookBoton'] = $true
    $Grilla.add_CellPainting({
        param($o, $e)
        try {
            if ($null -eq $e -or $null -eq $e.Graphics -or $e.RowIndex -lt 0) { return }
            $tag = $o.Tag
            if (-not ($tag -is [hashtable]) -or -not $tag.ContainsKey('Botones')) { return }
            $nom = ''
            try { $nom = [string]$o.Columns[$e.ColumnIndex].Name } catch { $nom = '' }
            if (-not $tag['Botones'].ContainsKey($nom)) { return }
            $e.PaintBackground($e.ClipBounds, $true)
            $celda = $o.Rows[$e.RowIndex].Cells[$e.ColumnIndex]
            $texto = ''
            try { $texto = [string]$celda.Value } catch { $texto = '' }
            if ([string]::IsNullOrWhiteSpace($texto)) {
                try { $texto = [string]$celda.OwningColumn.Text } catch { $texto = '' }
            }
            $g = $e.Graphics
            $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $r = New-Object System.Drawing.Rectangle(($e.CellBounds.X + 6), ($e.CellBounds.Y + 6), ($e.CellBounds.Width - 12), ($e.CellBounds.Height - 12))
            if ($r.Width -gt 8 -and $r.Height -gt 8) {
                $br = New-Object System.Drawing.SolidBrush($C_CAMPO)
                $g.FillRectangle($br, $r)
                $br.Dispose()
                $pl = New-Object System.Drawing.Pen($C_LINEA2, 1)
                $g.DrawRectangle($pl, $r.X, $r.Y, ($r.Width - 1), ($r.Height - 1))
                $pl.Dispose()
                $sf = New-Object System.Drawing.StringFormat
                $sf.Alignment = [System.Drawing.StringAlignment]::Center
                $sf.LineAlignment = [System.Drawing.StringAlignment]::Center
                $tb = New-Object System.Drawing.SolidBrush($C_ACENTO)
                $g.DrawString($texto, $o.Font, $tb, $r, $sf)
                $tb.Dispose()
                $sf.Dispose()
            }
            $e.Handled = $true
        } catch { }
    })
}

$script:Desplegables = New-Object System.Collections.ArrayList

function Sincronizar-Desplegable {
    param($Boton, $Combo)
    try {
        if ($null -eq $Boton -or $null -eq $Combo) { return }
        $t = ''
        if ($Combo.SelectedIndex -ge 0) { $t = [string]$Combo.Items[$Combo.SelectedIndex] }
        $Boton.Text = '  ' + $t + '   ' + [string][char]0x25BE
    } catch { }
}

function Sincronizar-Desplegables {
    foreach ($d in $script:Desplegables) {
        try { Sincronizar-Desplegable $d.Boton $d.Combo } catch { }
    }
}

function Mostrar-Desplegable {
    param($Boton, $Combo)
    try {
        if ($null -eq $Boton -or $null -eq $Combo) { return }
        if ($Combo.Items.Count -le 0) { return }
        $pop = New-Object System.Windows.Forms.Form
        $pop.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
        $pop.ShowInTaskbar = $false
        $pop.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
        $pop.BackColor = $C_LINEA2
        $pop.TopMost = $true
        $pop.Padding = New-Object System.Windows.Forms.Padding(1)
        $lst = New-Object System.Windows.Forms.ListBox
        $lst.BorderStyle = [System.Windows.Forms.BorderStyle]::None
        $lst.BackColor = $C_PANEL
        $lst.ForeColor = $C_TEXTO
        $lst.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
        $lst.DrawMode = [System.Windows.Forms.DrawMode]::OwnerDrawFixed
        $lst.ItemHeight = 30
        $lst.IntegralHeight = $false
        $lst.Dock = [System.Windows.Forms.DockStyle]::Fill
        for ($i = 0; $i -lt $Combo.Items.Count; $i++) { [void]$lst.Items.Add([string]$Combo.Items[$i]) }
        $lst.SelectedIndex = $Combo.SelectedIndex
        $lst.add_DrawItem({
            param($lo, $le)
            try {
                if ($le.Index -lt 0) { return }
                $texto = [string]$lo.Items[$le.Index]
                $sel = (($le.State -band [System.Windows.Forms.DrawItemState]::Selected) -ne 0)
                $fondo = $C_PANEL
                $tinta = $C_TEXTO
                if ($sel) { $fondo = $C_SEL; $tinta = $C_ACENTO }
                $br = New-Object System.Drawing.SolidBrush($fondo)
                $le.Graphics.FillRectangle($br, $le.Bounds)
                $br.Dispose()
                $tb = New-Object System.Drawing.SolidBrush($tinta)
                $le.Graphics.DrawString($texto, $lo.Font, $tb, [float]($le.Bounds.X + 12), [float]($le.Bounds.Y + 7))
                $tb.Dispose()
            } catch { }
        })
        $lst.add_MouseClick({
            param($lo, $le)
            try {
                $i = [int]$lo.SelectedIndex
                if ($i -ge 0) { $Combo.SelectedIndex = $i }
            } catch { }
            try { $pop.Close() } catch { }
        })
        $pop.Controls.Add($lst)
        $pop.add_Deactivate({
            param($o, $e)
            try { $o.Close() } catch { }
        })
        $alto = [int]($Combo.Items.Count * 30 + 4)
        $pt = $Boton.PointToScreen((New-Object System.Drawing.Point(0, $Boton.Height)))
        $pop.Size = New-Object System.Drawing.Size([int]$Boton.Width, $alto)
        $pop.Location = $pt
        $pop.Show()
    } catch { }
}

function New-Desplegable {
    param($Combo, [int]$Ancho = 200, [int]$Alto = 30)
    if ($null -eq $Combo) { return $null }
    $b = New-Object System.Windows.Forms.Button
    $b.Size = New-Object System.Drawing.Size($Ancho, $Alto)
    $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $b.UseVisualStyleBackColor = $false
    $b.BackColor = $C_CAMPO
    $b.ForeColor = $C_TEXTO
    $b.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    $b.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $b.FlatAppearance.BorderSize = 1
    $b.FlatAppearance.BorderColor = $C_LINEA
    $b.FlatAppearance.MouseOverBackColor = $C_HOVER
    $b.FlatAppearance.MouseDownBackColor = $C_SEL
    $Combo.Visible = $false
    $b.add_Click({
        param($o, $e)
        Mostrar-Desplegable $b $Combo
    })
    $Combo.add_SelectedIndexChanged({
        param($o, $e)
        Sincronizar-Desplegable $b $Combo
    })
    [void]$script:Desplegables.Add(@{ Boton = $b; Combo = $Combo })
    Sincronizar-Desplegable $b $Combo
    return $b
}

function Exportar-Informe {
    try {
        $sfd = New-Object System.Windows.Forms.SaveFileDialog
        $sfd.Filter = 'Texto (*.txt)|*.txt'
        $sfd.Title = 'Guardar el informe del PC'
        $sfd.FileName = 'Marea-informe-' + (Get-Date -Format 'yyyy-MM-dd-HHmm') + '.txt'
        try { $sfd.InitialDirectory = [Environment]::GetFolderPath('MyDocuments') } catch { }
        $res = $sfd.ShowDialog($form)
        if ($res -ne [System.Windows.Forms.DialogResult]::OK) { return }
        $l = New-Object System.Collections.ArrayList
        [void]$l.Add('Marea - Informe del equipo')
        [void]$l.Add('Generado: ' + (Get-Date -Format 'dd/MM/yyyy HH:mm'))
        [void]$l.Add('Equipo: ' + $env:COMPUTERNAME + '   Usuario: ' + $env:USERNAME)
        [void]$l.Add('Version de Marea: ' + $script:VersionApp)
        [void]$l.Add('')
        [void]$l.Add('MEMORIA')
        try {
            $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
            $tot = [Math]::Round(([double]$os.TotalVisibleMemorySize / 1048576), 1)
            $lib = [Math]::Round(([double]$os.FreePhysicalMemory / 1048576), 1)
            [void]$l.Add('  RAM total: ' + $tot + ' GB')
            [void]$l.Add('  RAM libre: ' + $lib + ' GB')
        } catch {
            [void]$l.Add('  No se pudo leer la memoria: ' + $_.Exception.Message)
        }
        [void]$l.Add('')
        [void]$l.Add('APLICACIONES (las que Marea puede quitar)')
        [void]$l.Add('  Nombre | RAM | Disco | Veces abierta | Tiempo de uso | Último uso | Nota')
        $n = 0
        foreach ($a in $script:Apps) {
            if ($a.Sistema) { continue }
            $n = $n + 1
            $ram = [string]$a.RamTxt
            if ([string]::IsNullOrWhiteSpace($ram)) { $ram = 'sin dato' }
            $disco = [string]$a.DiscoTxt
            if ([string]::IsNullOrWhiteSpace($disco)) { $disco = 'sin dato' }
            $veces = [string]$a.VecesTxt
            if ([string]::IsNullOrWhiteSpace($veces)) { $veces = 'sin dato' }
            $tiempo = [string]$a.TiempoTxt
            if ([string]::IsNullOrWhiteSpace($tiempo)) { $tiempo = 'sin dato' }
            $ult = [string]$a.Ultima
            if ([string]::IsNullOrWhiteSpace($ult)) { $ult = 'sin dato' }
            $nota = [string]$a.Nota
            if ([string]::IsNullOrWhiteSpace($nota)) { $nota = '-' }
            [void]$l.Add('  ' + [string]$a.Nombre + ' | ' + $ram + ' | ' + $disco + ' | ' + $veces + ' | ' + $tiempo + ' | ' + $ult + ' | ' + $nota)
        }
        if ($n -eq 0) { [void]$l.Add('  Todavía no se leyó la lista: abra Aplicaciones y vuelva a guardar el informe.') }
        [void]$l.Add('')
        [void]$l.Add('DRIVERS')
        $pd = 0
        try { $pd = [int]$script:gridDrivers.Rows.Count } catch { $pd = 0 }
        [void]$l.Add('  Paquetes leidos: ' + $pd)
        [void]$l.Add('')
        [void]$l.Add('CACHE Y ARCHIVOS')
        try {
            foreach ($r in $script:gridBoost.Rows) {
                $d = $r.Tag
                if ($null -eq $d) { continue }
                $tam = [string]$r.Cells['Tamano'].Value
                if ([string]::IsNullOrWhiteSpace($tam)) { $tam = 'sin medir' }
                [void]$l.Add('  ' + [string]$r.Cells['Nombre'].Value + ' | ' + [string]$r.Cells['Detalle'].Value + ' | ' + $tam)
            }
        } catch { }
        [void]$l.Add('')
        [void]$l.Add('AJUSTES')
        [void]$l.Add('  Idioma: ' + $script:Idioma)
        [void]$l.Add('  Ventana al abrir: ' + $script:VentanaApp)
        [void]$l.Add('  Pestana al abrir: ' + $script:PestanaApp)
        [void]$l.Add('  Filas: ' + $script:FilasApp)
        [void]$l.Add('  Refresco de RAM: ' + $script:RefrescoApp + ' segundos (0 = apagado)')
        [void]$l.Add('  Aviso de Windows al terminar: ' + $(if ($script:AvisoApp) { 'si' } else { 'no' }))
        [void]$l.Add('')
        [void]$l.Add('Nota: Windows no guarda cuanto tiempo usa cada app. El uso que aparece arriba es lo que')
        [void]$l.Add('Marea mide desde que la instalaste. La RAM y el disco son datos reales del sistema.')
        [System.IO.File]::WriteAllLines($sfd.FileName, [string[]]$l.ToArray())
        [void][System.Windows.Forms.MessageBox]::Show(('Informe guardado en:' + "`r`n" + $sfd.FileName), 'Marea')
    } catch {
        try { [void][System.Windows.Forms.MessageBox]::Show(('No pude guardar el informe: ' + $_.Exception.Message), 'Marea') } catch { }
    }
}

function Borrar-HistorialUso {
    try {
        $r = [System.Windows.Forms.MessageBox]::Show('Se borra el historial de uso que Marea mide desde que la instalaste. No toca ninguna app ni ningun archivo tuyo. ¿Desea continuar?', 'Marea', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
        if ($r -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        if (Test-Path -LiteralPath $script:RutaUso) { Remove-Item -LiteralPath $script:RutaUso -Force -ErrorAction SilentlyContinue }
        $script:UsoDesde = ''
        [void][System.Windows.Forms.MessageBox]::Show('Listo, el historial de uso quedo vacio. Marea empieza a medir de nuevo desde ahora.', 'Marea')
        Invoke-Refrescar
    } catch { }
}

function Get-Definicion {
    param([string[]]$Nombres)
    $partes = @()
    foreach ($n in $Nombres) {
        $f = Get-Item ('function:' + $n) -ErrorAction SilentlyContinue
        if ($null -ne $f) { $partes += ('function ' + $n + ' {' + $f.Definition + '}') }
    }
    return ($partes -join "`r`n")
}

function Iniciar-Reloj {
    if ($null -ne $script:Reloj) { return }
    $script:Reloj = New-Object System.Windows.Forms.Timer
    $script:Reloj.Interval = 300
    $script:Reloj.add_Tick({
        if ($null -eq $script:Trabajo) { return }
        $t = $script:Trabajo
        if (-not $t.Manejador.IsCompleted) { return }
        $script:Trabajo = $null
        $salida = $null
        try { $salida = $t.Ps.EndInvoke($t.Manejador) } catch { $salida = $null }
        if (-not $t.Fijo) { try { $t.Ps.Dispose() } catch { } }
        if ($null -ne $t.Fin) { try { & $t.Fin $salida } catch { } }
        Play-Sonido
    })
    $script:Reloj.Start()
}

function Iniciar-Trabajo {
    param([string]$Codigo, [scriptblock]$Fin)
    if ($null -ne $script:Trabajo) { return $false }
    try {
        $ps = [PowerShell]::Create()
        [void]$ps.AddScript($Codigo)
        $manejador = $ps.BeginInvoke()
        $script:Trabajo = @{ Ps = $ps; Manejador = $manejador; Fin = $Fin; Fijo = $false }
        Iniciar-Reloj
        return $true
    } catch {
        $script:Trabajo = $null
        return $false
    }
}

function Ejecutar-Update {
    param([string]$Codigo, [scriptblock]$Fin)
    if ($null -ne $script:Trabajo) { return $false }
    try {
        if ($null -eq $script:SesionUpdate) { $script:SesionUpdate = [PowerShell]::Create() }
        $ps = $script:SesionUpdate
        try { $ps.Commands.Clear() } catch { }
        [void]$ps.AddScript($Codigo)
        $manejador = $ps.BeginInvoke()
        $script:Trabajo = @{ Ps = $ps; Manejador = $manejador; Fin = $Fin; Fijo = $true }
        Iniciar-Reloj
        return $true
    } catch {
        $script:Trabajo = $null
        return $false
    }
}

function Pintar-Lateral {
    foreach ($v in $script:Vistas) {
        $item = $script:ItemsLateral[$v.Id]
        if ($null -eq $item) { continue }
        $datos = $item.Tag
        $activo = ($v.Id -eq $script:VistaActual)
        if ($activo) {
            $item.BackColor = $C_LATERAL
            $datos.Barra.BackColor = $C_ACENTO
            $datos.Titulo.ForeColor = $C_BLANCO
            $datos.Icono.ForeColor = $C_ACENTO
            $datos.Caja.BackColor = $C_LATERAL
            $datos.Titulo.BackColor = $C_LATERAL
            $datos.Icono.BackColor = $C_LATERAL
        } else {
            $item.BackColor = $C_LATERAL
            $datos.Barra.BackColor = $C_LATERAL
            $datos.Titulo.ForeColor = $C_TEXTO2
            $datos.Icono.ForeColor = $C_TEXTO3
            $datos.Caja.BackColor = $C_LATERAL
            $datos.Titulo.BackColor = $C_LATERAL
            $datos.Icono.BackColor = $C_LATERAL
        }
    }
}

function New-ItemLateral {
    param($Vista)
    $id = [string]$Vista.Id
    $item = New-Object System.Windows.Forms.Panel
    $item.Height = 56
    $item.Dock = [System.Windows.Forms.DockStyle]::Top
    $item.BackColor = $C_LATERAL
    $item.Cursor = [System.Windows.Forms.Cursors]::Hand

    $barra = New-Object System.Windows.Forms.Panel
    $barra.Width = 4
    $barra.Dock = [System.Windows.Forms.DockStyle]::Left
    $barra.BackColor = $C_LATERAL

    $caja = New-Object System.Windows.Forms.Panel
    $caja.Size = New-Object System.Drawing.Size(188, 56)
    $caja.Location = New-Object System.Drawing.Point(18, 0)
    $caja.BackColor = $C_LATERAL

    $ico = New-Object System.Windows.Forms.Label
    $ico.Text = [string]$Vista.Icono
    $ico.Font = New-Object System.Drawing.Font($C_FUENTE_ICONO, 14)
    $ico.ForeColor = $C_TEXTO2
    $ico.AutoSize = $false
    $ico.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $ico.Size = New-Object System.Drawing.Size(34, 34)
    $ico.Location = New-Object System.Drawing.Point(0, 11)
    $ico.BackColor = $C_LATERAL

    $tit = New-Object System.Windows.Forms.Label
    $tit.Text = [string]$Vista.Titulo
    $tit.Font = New-Object System.Drawing.Font('Segoe UI', 10.5, [System.Drawing.FontStyle]::Bold)
    $tit.ForeColor = $C_TEXTO
    $tit.AutoSize = $false
    $tit.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    $tit.Location = New-Object System.Drawing.Point(44, 11)
    $tit.Size = New-Object System.Drawing.Size(140, 34)
    $tit.BackColor = $C_LATERAL

    $caja.Controls.Add($ico)
    $caja.Controls.Add($tit)

    $item.Controls.Add($caja)
    $item.Controls.Add($barra)
    $item.Tag = @{ Barra = $barra; Icono = $ico; Titulo = $tit; Sub = $null; Caja = $caja; Id = $id }

    $accion = [scriptblock]::Create("Mostrar-Vista '" + $id + "'")
    $item.add_Click($accion)
    $caja.add_Click($accion)
    $ico.add_Click($accion)
    $tit.add_Click($accion)

    $entrar = {
        param($o, $e)
        try {
            $it = $o
            if (-not ($o.Tag -is [hashtable])) { $it = $o.Parent }
            if ($null -eq $it -or -not ($it.Tag -is [hashtable])) { return }
            if ([string]$it.Tag.Id -eq [string]$script:VistaActual) { return }
            $it.BackColor = $C_HOVER
            $it.Tag.Caja.BackColor = $C_HOVER
            $it.Tag.Icono.BackColor = $C_HOVER
            $it.Tag.Titulo.BackColor = $C_HOVER
        } catch { }
    }
    $salir = {
        param($o, $e)
        try {
            $it = $o
            if (-not ($o.Tag -is [hashtable])) { $it = $o.Parent }
            if ($null -eq $it -or -not ($it.Tag -is [hashtable])) { return }
            $it.BackColor = $C_LATERAL
            $it.Tag.Caja.BackColor = $C_LATERAL
            $it.Tag.Icono.BackColor = $C_LATERAL
            $it.Tag.Titulo.BackColor = $C_LATERAL
            Pintar-Lateral
        } catch { }
    }
    foreach ($c in @($item, $caja, $ico, $tit)) {
        $c.add_MouseEnter($entrar)
        $c.add_MouseLeave($salir)
    }

    $script:ItemsLateral[$id] = $item
    return $item
}

function New-Vista {
    param([string]$Id)
    $p = New-Object System.Windows.Forms.Panel
    $p.Dock = [System.Windows.Forms.DockStyle]::Fill
    $p.BackColor = $C_FONDO
    $p.Visible = $false
    Set-Degradado $p $C_FONDO1 $C_FONDO2
    $barrido = New-Object System.Windows.Forms.Panel
    $barrido.Height = 3
    $barrido.Width = 0
    $barrido.Location = New-Object System.Drawing.Point(0, 0)
    $barrido.BackColor = $C_ACENTO2
    $barrido.Visible = $false
    $p.Controls.Add($barrido)
    $barrido.BringToFront()
    $p.Tag = $barrido
    $script:PanelesVistas[$Id] = $p
    return $p
}

function Mostrar-Vista {
    param([string]$Id)
    if ($Id -eq $script:VistaActual) { return }
    $script:VistaActual = $Id
    foreach ($v in $script:Vistas) {
        $p = $script:PanelesVistas[$v.Id]
        if ($null -ne $p) { $p.Visible = ($v.Id -eq $Id) }
    }
    Pintar-Lateral
    $vp = $script:PanelesVistas[$Id]
    if ($null -ne $vp -and $null -ne $vp.Tag) {
        $script:Barrido = $vp.Tag
        $script:BarridoPaso = 0
        $script:Barrido.Width = 0
        $script:Barrido.Visible = $true
        $script:Barrido.BringToFront()
    }
    Iniciar-Animaciones
    if (-not $script:Cargada.ContainsKey($Id) -or -not $script:Cargada[$Id]) {
        if ($Id -eq 'update') { Cargar-Update }
        elseif ($Id -eq 'drivers') { Cargar-Drivers }
        elseif ($Id -eq 'boost') { Cargar-Boost }
        elseif ($Id -eq 'games') { Cargar-Juegos }
        elseif ($Id -eq 'aligerar') { Cargar-Aligerar }
    }
}

# ---------------------------------------------------------------------
#  Home: bienvenida con el pescador saludando.
# ---------------------------------------------------------------------
# ---------------------------------------------------------------------
#  PANTALLA DE INICIO: escena nocturna dibujada con codigo (sin imagenes).
# ---------------------------------------------------------------------
function Dibujar-Gaviotas {
    param($g, [int]$ancho, [int]$alto, [int]$paso, [double]$oy, [double]$s)
    $pluma = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(215, 214, 226, 240), [float]([Math]::Max(1.4, 2.0 * $s)))
    $aves = @(
        @(0.16, 0.09, 1.05, 0.0), @(0.33, 0.05, 0.80, 1.7),
        @(0.60, 0.12, 0.95, 3.1), @(0.79, 0.06, 0.72, 4.6))
    foreach ($a in $aves) {
        $fx = [double]$a[0]
        $fy = [double]$a[1]
        $fe = [double]$a[2]
        $ph = [double]$a[3]
        $x = ($ancho * $fx) + ([Math]::Sin(($paso * 0.006) + $ph) * 30.0)
        $y = $oy + ($alto * $fy) + ([Math]::Sin(($paso * 0.02) + $ph) * 7.0)
        $w = 17.0 * $fe * $s
        $hh = (7.0 * $fe * $s) + ([Math]::Sin(($paso * 0.19) + $ph) * 4.5 * $fe * $s)
        $camino = New-Object System.Drawing.Drawing2D.GraphicsPath
        $camino.AddBezier([float]($x - $w), [float]$y, [float]($x - ($w * 0.62)), [float]($y - $hh), [float]($x - ($w * 0.2)), [float]($y - $hh), [float]$x, [float]$y)
        $camino.AddBezier([float]$x, [float]$y, [float]($x + ($w * 0.2)), [float]($y - $hh), [float]($x + ($w * 0.62)), [float]($y - $hh), [float]($x + $w), [float]$y)
        $g.DrawPath($pluma, $camino)
        $camino.Dispose()
    }
    $pluma.Dispose()
}

function Dibujar-PescadorHome {
    param($g, [int]$ancho, [int]$alto, [int]$paso)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $yAgua = [int]($alto * 0.68)
    Dibujar-CieloYAgua $g $ancho $alto $yAgua

    # estrellas que titilan
    $estrellas = @(@(0.08, 0.10), @(0.17, 0.30), @(0.26, 0.06), @(0.33, 0.22), @(0.41, 0.12), @(0.49, 0.34), @(0.55, 0.05),
        @(0.62, 0.18), @(0.70, 0.08), @(0.88, 0.14), @(0.94, 0.32), @(0.12, 0.46), @(0.30, 0.42), @(0.46, 0.50),
        @(0.66, 0.40), @(0.82, 0.36), @(0.92, 0.52), @(0.05, 0.60), @(0.38, 0.64), @(0.76, 0.58))
    $i = 0
    foreach ($e in $estrellas) {
        $br = [Math]::Sin(($paso * 0.05) + ($i * 1.9))
        $alfa = [int](120 + ($br * 90))
        $r = 1.6 + (($i % 3) * 0.7)
        $pe = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb($alfa, 226, 236, 252))
        $g.FillEllipse($pe, [float]($ancho * [double]$e[0]), [float]($yAgua * [double]$e[1]), [float]$r, [float]$r)
        $pe.Dispose()
        $i = $i + 1
    }

    # luna con brillo suave y reflejo
    $rl = [Math]::Max(18.0, [Math]::Min(46.0, $ancho * 0.085))
    $lx = [float]($ancho * 0.74)
    $ly = [float]($yAgua * 0.24)
    foreach ($halo in @(@(3.2, 14), @(2.3, 24), @(1.6, 38))) {
        $rh = $rl * [double]$halo[0]
        $ph = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb([int]$halo[1], 190, 214, 244))
        $g.FillEllipse($ph, [float]($lx - $rh), [float]($ly - $rh), [float]($rh * 2), [float]($rh * 2))
        $ph.Dispose()
    }
    $pl = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(244, 240, 222))
    $g.FillEllipse($pl, [float]($lx - $rl), [float]($ly - $rl), [float]($rl * 2), [float]($rl * 2))
    $pl.Dispose()
    $pc = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(46, 170, 160, 130))
    $g.FillEllipse($pc, [float]($lx - ($rl * 0.45)), [float]($ly - ($rl * 0.30)), [float]($rl * 0.42), [float]($rl * 0.42))
    $g.FillEllipse($pc, [float]($lx + ($rl * 0.10)), [float]($ly + ($rl * 0.18)), [float]($rl * 0.55), [float]($rl * 0.55))
    $g.FillEllipse($pc, [float]($lx + ($rl * 0.20)), [float]($ly - ($rl * 0.52)), [float]($rl * 0.26), [float]($rl * 0.26))
    $pc.Dispose()
    for ($k = 0; $k -lt 6; $k++) {
        $ancR = $rl * (1.8 - ($k * 0.22)) * (1 + ([Math]::Sin(($paso * 0.04) + $k) * 0.08))
        $pr = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(70 - ($k * 8), 214, 226, 244), [float]2)
        $yr = [float]($yAgua + 6 + ($k * 9))
        $g.DrawLine($pr, [float]($lx - $ancR), $yr, [float]($lx + $ancR), $yr)
        $pr.Dispose()
    }

    Dibujar-Gaviotas $g $ancho $yAgua $paso 0 1.0
    Dibujar-Burbujas $g $ancho $alto $yAgua $paso
    Dibujar-Ola $g $ancho $yAgua $paso 5.0

    # delfin lejano que salta de un lado a otro
    $recorrido = $ancho + 240
    $dx = [float]((($paso * 1.3) % $recorrido) - 120)
    $salto = [Math]::Sin(($paso * 0.09))
    Dibujar-Delfin $g $dx ([float]($yAgua - 20 - ([Math]::Abs($salto) * 24))) 0.62 ([double]($salto * 14))

    # ballena que asoma a la izquierda
    $escB = [Math]::Max(0.55, [Math]::Min(1.1, $ancho / 380.0))
    $xb = [float](($ancho * 0.02) + ([Math]::Sin($paso * 0.011) * ($ancho * 0.02)))
    $yb = [float]($yAgua - (34 * $escB) - ([Math]::Sin($paso * 0.028) * 5))
    $respira = 1 + ([Math]::Sin($paso * 0.07) * 0.022)
    Dibujar-Ballena $g $xb $yb ($escB * $respira) ([double]([Math]::Cos($paso * 0.011) * 4)) $paso $false

    # bote con el marinero y su gatito
    $esc = [Math]::Max(0.9, [Math]::Min(1.9, $ancho / 215.0))
    $xBote = [int]($ancho * 0.56)
    $yBote = $yAgua + ([Math]::Sin($paso * 0.05) * 3)
    $tirar = [Math]::Sin($paso * 0.12) * 6
    Dibujar-Tripulacion $g $xBote $yBote $esc $paso $false $tirar

    # pececito que salta cerca del bote
    $ciclo = $paso % 170
    if ($ciclo -lt 52) {
        $t = $ciclo / 52.0
        $px = ($ancho * 0.74) + ($t * $ancho * 0.18)
        $py = $yAgua - ([Math]::Sin([Math]::PI * $t) * 40.0) - 4
        Dibujar-PezChico $g ([float]$px) ([float]$py) 1.5 ([double](-32.0 + ($t * 64.0))) $paso 0
    }
}

function New-VistaHome {
    $v = New-Vista 'home'
    $t = New-Object System.Windows.Forms.TableLayoutPanel
    $t.Dock = [System.Windows.Forms.DockStyle]::Fill
    $t.ColumnCount = 2
    $t.RowCount = 1
    $t.BackColor = $C_FONDO1
    Add-Columna $t 'pct' 58
    Add-Columna $t 'pct' 42
    Add-Fila $t 'pct' 100

    $izq = New-Object System.Windows.Forms.Panel
    $izq.Dock = [System.Windows.Forms.DockStyle]::Fill
    $izq.BackColor = $C_FONDO1

    $hola = New-Object System.Windows.Forms.Label
    $hola.Text = (T 'Bienvenido a Marea')
    $hola.Font = New-Object System.Drawing.Font('Segoe UI Light', 30)
    $hola.ForeColor = $C_BLANCO
    $hola.AutoSize = $false
    $hola.Location = New-Object System.Drawing.Point(44, 34)
    $hola.Size = New-Object System.Drawing.Size(540, 56)

    $intro = New-Object System.Windows.Forms.Label
    $intro.Text = (T 'Bienvenido a Marea. Desde aquí puede mantener su equipo al día: revisar las aplicaciones instaladas, la memoria que utilizan y lo que es seguro limpiar. Todo sale de su propio equipo, sin numeros inventados: si algo no se puede medir, te lo dice. Si buscas drivers, empeza por Update. Si la PC esta lenta, proba Boost. Y nada se borra sin que vos lo marques y confirmes. Gracias por elegir Marea.')
    $intro.Font = New-Object System.Drawing.Font('Segoe UI', 10.5)
    $intro.ForeColor = $C_TEXTO2
    $intro.AutoSize = $false
    $intro.UseMnemonic = $false
    $intro.AutoEllipsis = $false
    $intro.Location = New-Object System.Drawing.Point(46, 98)
    $intro.Size = New-Object System.Drawing.Size(506, 200)

    $izq.Controls.Add($hola)
    $izq.Controls.Add($intro)

    $y = 306
    foreach ($vi in $script:Vistas) {
        if ($vi.Id -eq 'home' -or $vi.Id -eq 'ajustes') { continue }
        $ico = New-Object System.Windows.Forms.Label
        $ico.Text = [string]$vi.Icono
        $ico.Font = New-Object System.Drawing.Font($C_FUENTE_ICONO, 12)
        $ico.ForeColor = $C_ACENTO
        $ico.AutoSize = $false
        $ico.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
        $ico.Location = New-Object System.Drawing.Point(46, $y)
        $ico.Size = New-Object System.Drawing.Size(30, 22)
        $nom = New-Object System.Windows.Forms.Label
        $nom.Text = [string]$vi.Titulo
        $nom.Font = New-Object System.Drawing.Font('Segoe UI', 10.5, [System.Drawing.FontStyle]::Bold)
        $nom.ForeColor = $C_TEXTO
        $nom.AutoSize = $false
        $nom.Location = New-Object System.Drawing.Point(80, $y)
        $nom.Size = New-Object System.Drawing.Size(180, 22)
        $des = New-Object System.Windows.Forms.Label
        $des.Text = [string]$vi.Sub
        $des.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
        $des.ForeColor = $C_TEXTO2
        $des.AutoSize = $false
        $des.Location = New-Object System.Drawing.Point(266, $y)
        $des.Size = New-Object System.Drawing.Size(300, 22)
        $izq.Controls.Add($ico)
        $izq.Controls.Add($nom)
        $izq.Controls.Add($des)
        $y = $y + 40
    }

    $gracias = New-Object System.Windows.Forms.Label
    $gracias.Text = (T 'Gracias por elegir Marea')
    $gracias.Font = New-Object System.Drawing.Font('Segoe UI', 11.5, [System.Drawing.FontStyle]::Italic)
    $gracias.ForeColor = $C_ACENTO
    $gracias.AutoSize = $false
    $gracias.Location = New-Object System.Drawing.Point(46, ($y + 26))
    $gracias.Size = New-Object System.Drawing.Size(460, 26)
    $izq.Controls.Add($gracias)

    $der = New-Object System.Windows.Forms.Panel
    $der.Dock = [System.Windows.Forms.DockStyle]::Fill
    $der.BackColor = $C_FONDO1
    $script:picHome = Nueva-Animacion 'home'
    $der.Controls.Add($script:picHome)

    [void]$t.Controls.Add($izq, 0, 0)
    [void]$t.Controls.Add($der, 1, 0)
    $v.Controls.Add($t)
    return $v
}

# ---------------------------------------------------------------------
#  Ajustes: idioma y opciones. Todo se guarda solo.
# ---------------------------------------------------------------------
function New-FilaAjuste {
    param($Padre, [string]$Titulo, [string]$Bajada, [int]$Y)
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $Titulo
    $l.Font = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
    $l.ForeColor = $C_TEXTO
    $l.AutoSize = $false
    $l.Location = New-Object System.Drawing.Point(44, $Y)
    $l.Size = New-Object System.Drawing.Size(430, 24)
    $s = New-Object System.Windows.Forms.Label
    $s.Text = $Bajada
    $s.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
    $s.ForeColor = $C_TEXTO2
    $s.AutoSize = $false
    $s.UseMnemonic = $false
    $s.Location = New-Object System.Drawing.Point(46, ($Y + 24))
    $s.Size = New-Object System.Drawing.Size(540, 34)
    $Padre.Controls.Add($l)
    $Padre.Controls.Add($s)
}

function New-ToggleAjuste {
    param($Padre, [bool]$Activo, [int]$Y, $AlCambiar)
    $b = New-Object System.Windows.Forms.Button
    $b.Size = New-Object System.Drawing.Size(160, 38)
    $b.Location = New-Object System.Drawing.Point(600, $Y)
    $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $b.Font = New-Object System.Drawing.Font('Segoe UI', 9.5, [System.Drawing.FontStyle]::Bold)
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    $b.FlatAppearance.BorderSize = 1
    if ($Activo) {
        $b.BackColor = $C_ACENTO
        $b.ForeColor = $C_FONDO
        $b.Text = (T 'PRENDIDO')
        $b.FlatAppearance.BorderColor = $C_ACENTO
    } else {
        $b.BackColor = $C_CAMPO
        $b.ForeColor = $C_TEXTO
        $b.Text = (T 'APAGADO')
        $b.FlatAppearance.BorderColor = $C_LINEA
    }
    $b.Tag = @{ Activo = $Activo; AlCambiar = $AlCambiar }
    $b.add_Click({
        param($o, $e)
        try {
            $d = $o.Tag
            $d.Activo = -not $d.Activo
            if ($d.Activo) {
                $o.BackColor = $C_ACENTO
                $o.ForeColor = $C_FONDO
                $o.Text = (T 'PRENDIDO')
                $o.FlatAppearance.BorderColor = $C_ACENTO
            } else {
                $o.BackColor = $C_CAMPO
                $o.ForeColor = $C_TEXTO
                $o.Text = (T 'APAGADO')
                $o.FlatAppearance.BorderColor = $C_LINEA
            }
            if ($null -ne $d.AlCambiar) { & $d.AlCambiar $d.Activo }
        } catch { }
    })
    $Padre.Controls.Add($b)
    return $b
}

function Mostrar-NotaReinicio {
    try {
        if ($null -ne $script:lblAjusteNota) {
            $script:lblAjusteNota.Text = (T 'Se aplica al reiniciar Marea.')
            $script:lblAjusteNota.Visible = $true
        }
        if ($null -ne $script:btnReiniciarMarea) { $script:btnReiniciarMarea.Visible = $true }
    } catch { }
}

function Add-BarraPanel {
    param($Caja, $Cuerpo, [int]$Ancho = 14)
    $barra = New-Object System.Windows.Forms.Panel
    $barra.Dock = [System.Windows.Forms.DockStyle]::Right
    $barra.Width = $Ancho
    $barra.BackColor = $C_FONDO1
    $barra.Tag = @{ Cuerpo = $Cuerpo; Arrastrando = $false; Grab = 0; Encima = $false }
    $Caja.Controls.Add($barra)
    $barra.BringToFront()

    $pintar = {
        param($o, $e)
        try {
            $g = $e.Graphics
            if ($null -eq $g) { return }
            $d = $o.Tag
            if ($null -eq $d) { return }
            $c = $d.Cuerpo
            if ($null -eq $c) { return }
            $alto = [int]$o.ClientSize.Height
            $ancho = [int]$o.ClientSize.Width
            if ($alto -lt 24) { return }
            $total = [int]$c.AutoScrollMinSize.Height
            if ($total -lt 1) {
                foreach ($hh in $c.Controls) {
                    if ($null -eq $hh) { continue }
                    if (($hh.Top + $hh.Height) -gt $total) { $total = [int]($hh.Top + $hh.Height) }
                }
            }
            $vis = [int]$c.ClientSize.Height
            if ($total -le 0 -or $vis -le 0 -or $total -le $vis) { return }
            $h = [int](($alto * $vis) / $total)
            if ($h -lt 34) { $h = 34 }
            if ($h -gt $alto) { $h = $alto }
            $pos = -[int]$c.AutoScrollPosition.Y
            if ($pos -lt 0) { $pos = 0 }
            $maxPos = $total - $vis
            if ($maxPos -lt 1) { $maxPos = 1 }
            if ($pos -gt $maxPos) { $pos = $maxPos }
            $y = [int]((($alto - $h) * $pos) / $maxPos)
            $col = [System.Drawing.Color]::FromArgb(58, 82, 116)
            if ($d.Encima -or $d.Arrastrando) { $col = $C_ACENTO }
            $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $br = New-Object System.Drawing.SolidBrush($col)
            $g.FillRectangle($br, [int](($ancho - 6) / 2), $y, 6, $h)
            $br.Dispose()
        } catch { }
    }
    $barra.add_Paint($pintar)

    # Mueve el pulgar para que quede centrado en la posicion del mouse.
    $moverA = {
        param($o, $centro)
        try {
            $d = $o.Tag
            $c = $d.Cuerpo
            $alto = [int]$o.ClientSize.Height
            $total = [int]$c.AutoScrollMinSize.Height
            if ($total -lt 1) {
                foreach ($hh in $c.Controls) {
                    if ($null -eq $hh) { continue }
                    if (($hh.Top + $hh.Height) -gt $total) { $total = [int]($hh.Top + $hh.Height) }
                }
            }
            $vis = [int]$c.ClientSize.Height
            $h = [int](($alto * $vis) / [Math]::Max(1, $total))
            if ($h -lt 34) { $h = 34 }
            if ($h -gt $alto) { $h = $alto }
            $maxY = [Math]::Max(1, $alto - $h)
            $maxPos = [Math]::Max(1, $total - $vis)
            $y = [int]$centro - [int]($h / 2)
            if ($y -lt 0) { $y = 0 }
            if ($y -gt $maxY) { $y = $maxY }
            $valor = [int](($y * $maxPos) / $maxY)
            $c.AutoScrollPosition = New-Object System.Drawing.Point(0, $valor)
            $o.Invalidate()
        } catch { }
    }

    $barra.add_MouseDown({
        param($o, $e)
        try {
            $o.Tag.Arrastrando = $true
            & $moverA $o ([int]$e.Y)
        } catch { }
    })
    $barra.add_MouseMove({
        param($o, $e)
        try {
            if (-not $o.Tag.Arrastrando) { return }
            & $moverA $o ([int]$e.Y)
        } catch { }
    })
    $barra.add_MouseUp({
        param($o, $e)
        try { $o.Tag.Arrastrando = $false; $o.Invalidate() } catch { }
    })
    $barra.add_MouseEnter({
        param($o, $e)
        try { $o.Tag.Encima = $true; $o.Invalidate() } catch { }
    })
    $barra.add_MouseLeave({
        param($o, $e)
        try { $o.Tag.Encima = $false; $o.Invalidate() } catch { }
    })

    $Cuerpo.add_Scroll({
        param($o, $e)
        try { $barra.Invalidate() } catch { }
    })
    $Cuerpo.add_Resize({
        param($o, $e)
        try { $barra.Invalidate() } catch { }
    })
    return $barra
}

function Nueva-FilaAjustes {
    # Una fila del panel de Ajustes. Devuelve el hueco de la derecha (donde va
    # el control) o $null si algo fallo. Cada fila va aislada: si una falla,
    # las demas se dibujan igual.
    param($Pila, [string]$Titulo, [string]$Bajada, [int]$Ancho, [scriptblock]$Contenido)
    try {
        $fila = New-Object System.Windows.Forms.Panel
        $fila.Dock = [System.Windows.Forms.DockStyle]::Fill
        $fila.Margin = New-Object System.Windows.Forms.Padding(0)
        $fila.BackColor = $C_FONDO1

        $l = New-Object System.Windows.Forms.Label
        $l.Text = $Titulo
        $l.Font = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
        $l.ForeColor = $C_TEXTO
        $l.AutoSize = $false
        $l.Location = New-Object System.Drawing.Point(44, 10)
        $l.Size = New-Object System.Drawing.Size(430, 24)
        $l.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left
        $fila.Controls.Add($l)

        $s = New-Object System.Windows.Forms.Label
        $s.Text = $Bajada
        $s.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
        $s.ForeColor = $C_TEXTO2
        $s.AutoSize = $false
        $s.UseMnemonic = $false
        $s.Location = New-Object System.Drawing.Point(46, 34)
        $s.Size = New-Object System.Drawing.Size(520, 34)
        $s.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left
        $fila.Controls.Add($s)

        $hueco = New-Object System.Windows.Forms.Panel
        $hueco.Dock = [System.Windows.Forms.DockStyle]::Right
        $hueco.Width = $Ancho + 24
        $hueco.BackColor = $C_FONDO1
        $hueco.Margin = New-Object System.Windows.Forms.Padding(0)
        $fila.Controls.Add($hueco)

        if ($null -ne $Contenido) { & $Contenido $hueco }

        $n = [int]$Pila.RowCount
        $Pila.RowCount = $n + 1
        $est = New-Object System.Windows.Forms.RowStyle
        $est.SizeType = [System.Windows.Forms.SizeType]::Absolute
        $est.Height = 76
        [void]$Pila.RowStyles.Add($est)
        [void]$Pila.Controls.Add($fila, 0, $n)
        return $hueco
    } catch { return $null }
}

function New-VistaAjustes {
    $v = New-Vista 'ajustes'
    $t = New-Object System.Windows.Forms.TableLayoutPanel
    $t.Dock = [System.Windows.Forms.DockStyle]::Fill
    $t.ColumnCount = 1
    $t.RowCount = 3
    $t.BackColor = $C_FONDO1
    Add-Columna $t 'pct' 100
    Add-Fila $t 'abs' 108
    Add-Fila $t 'pct' 100
    Add-Fila $t 'abs' 52
    $enc = New-Encabezado 'Ajustes de Marea' 'Estas opciones se guardan solas.'
    [void]$t.Controls.Add($enc, 0, 0)

    # Caja: ocupa la celda del medio. El cuerpo entra con Dock=Fill y el
    # scroll lo maneja WinForms (AutoScroll). No se calcula ningun ancho a mano
    # y el cuerpo nunca es mas ancho que la caja.
    $caja = New-Object System.Windows.Forms.Panel
    $caja.Dock = [System.Windows.Forms.DockStyle]::Fill
    $caja.BackColor = $C_FONDO1

    $cuerpo = New-Object System.Windows.Forms.Panel
    $cuerpo.Dock = [System.Windows.Forms.DockStyle]::Fill
    $cuerpo.BackColor = $C_FONDO1
    $cuerpo.AutoScroll = $true
    $cuerpo.Margin = New-Object System.Windows.Forms.Padding(0)
    [void]$caja.Controls.Add($cuerpo)

    # Lista de filas: se apila sola (Dock=Top + AutoSize), asi el alto del
    # contenido lo calcula WinForms y no nosotros.
    $pila = New-Object System.Windows.Forms.TableLayoutPanel
    $pila.Dock = [System.Windows.Forms.DockStyle]::Top
    $pila.AutoSize = $true
    $pila.AutoSizeMode = [System.Windows.Forms.AutoSizeMode]::GrowAndShrink
    $pila.ColumnCount = 1
    $pila.RowCount = 0
    $pila.BackColor = $C_FONDO1
    $pila.Margin = New-Object System.Windows.Forms.Padding(0)
    $pila.Padding = New-Object System.Windows.Forms.Padding(0, 6, 18, 12)
    Add-Columna $pila 'pct' 100
    [void]$cuerpo.Controls.Add($pila)
    # El alto del contenido lo publica la propia pila, asi la barra sabe
    # cuanto hay para recorrer sin que lo calculemos a mano.
    $pila.add_SizeChanged({
        param($o, $e)
        try {
            if ([int]$cuerpo.AutoScrollMinSize.Height -ne [int]$o.Height) {
                $cuerpo.AutoScrollMinSize = New-Object System.Drawing.Size(0, [int]$o.Height)
            }
        } catch { }
    })

    # Barra propia: flota encima de la barra nativa (que queda tapada) y se
    # pega al borde derecho con Anchor. La caja todavia mide su tamano por
    # defecto (200x100), asi que arranca ahi y el Anchor la sigue.
    $barra = @(Add-BarraPanel $caja $cuerpo 18)[-1]
    try {
        $barra.Dock = [System.Windows.Forms.DockStyle]::None
        $barra.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right
        $barra.Location = New-Object System.Drawing.Point(([int]$caja.ClientSize.Width - 18), 0)
        $barra.Size = New-Object System.Drawing.Size(18, [int]$caja.ClientSize.Height)
        $barra.BringToFront()
    } catch { }

    [void]$t.Controls.Add($caja, 0, 1)

    $pie = New-Object System.Windows.Forms.Panel
    $pie.Dock = [System.Windows.Forms.DockStyle]::Fill
    $pie.BackColor = $C_FONDO1
    $pie.add_Paint({
        param($o, $e)
        try {
            $l = New-Object System.Drawing.Pen($C_LINEA, 1)
            $e.Graphics.DrawLine($l, 34, 0, ([int]$o.Width - 34), 0)
            $l.Dispose()
        } catch { }
    })
    $script:lblAjusteNota = New-Object System.Windows.Forms.Label
    $script:lblAjusteNota.Text = ''
    $script:lblAjusteNota.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
    $script:lblAjusteNota.ForeColor = $C_NARANJO
    $script:lblAjusteNota.AutoSize = $false
    $script:lblAjusteNota.Location = New-Object System.Drawing.Point(46, 16)
    $script:lblAjusteNota.Size = New-Object System.Drawing.Size(430, 22)
    $script:lblAjusteNota.Visible = $false
    $pie.Width = 826
    $pie.Controls.Add($script:lblAjusteNota)

    $script:btnReiniciarMarea = New-Boton 'Reiniciar Marea ahora' 210
    $script:btnReiniciarMarea.Location = New-Object System.Drawing.Point(600, 10)
    $script:btnReiniciarMarea.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
    $script:btnReiniciarMarea.Visible = $false
    $script:btnReiniciarMarea.add_Click({
        try {
            $vbs = ''
            try { $vbs = Join-Path $script:CarpetaApp 'Marea.vbs' } catch { $vbs = '' }
            if ($script:Lanzador -ne '') { $vbs = $script:Lanzador }
            if (-not [string]::IsNullOrWhiteSpace($vbs) -and (Test-Path -LiteralPath $vbs)) {
                Start-Process -FilePath $vbs
            } else {
                Start-Process -FilePath 'powershell.exe' -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "' + $script:RutaPs1 + '"')
            }
        } catch { }
        try { $form.Close() } catch { }
    })
    $pie.Controls.Add($script:btnReiniciarMarea)
    [void]$t.Controls.Add($pie, 0, 2)

    # --- 1. idioma
    [void](Nueva-FilaAjustes $pila 'Idioma' 'Cambia el idioma de toda la interfaz. Se aplica al reiniciar Marea.' 250 {
        param($h)
        $cmb = New-Object System.Windows.Forms.ComboBox
        $cmb.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
        $cmb.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $cmb.BackColor = $C_CAMPO
        $cmb.ForeColor = $C_TEXTO
        $cmb.Font = New-Object System.Drawing.Font('Segoe UI', 10)
        $cmb.Size = New-Object System.Drawing.Size(250, 30)
        $cmb.Location = New-Object System.Drawing.Point(0, 22)
        $cmb.Tag = 'idioma'
        $idiomas = @(
            @{ Id = 'es'; Nom = (T 'Espanol') },
            @{ Id = 'en'; Nom = 'English' },
            @{ Id = 'it'; Nom = 'Italiano' },
            @{ Id = 'de'; Nom = 'Deutsch' },
            @{ Id = 'ru'; Nom = (U '\u0420\u0443\u0441\u0441\u043A\u0438\u0439') },
            @{ Id = 'zh'; Nom = (U '\u4E2D\u6587') }
        )
        foreach ($x in $idiomas) { [void]$cmb.Items.Add([string]$x.Nom) }
        for ($k = 0; $k -lt $idiomas.Count; $k++) {
            if ([string]$idiomas[$k].Id -eq $script:Idioma) { $cmb.SelectedIndex = $k }
        }
        $cmb.add_SelectedIndexChanged({
            param($o, $e)
            try {
                $idx = [int]$o.SelectedIndex
                $ids = @('es', 'en', 'it', 'de', 'ru', 'zh')
                if ($idx -lt 0 -or $idx -ge $ids.Count) { return }
                $script:Idioma = $ids[$idx]
                Guardar-Ajustes
                Mostrar-NotaReinicio
            } catch { }
        })
        $h.Controls.Add($cmb)
        $btn = New-Desplegable $cmb 250 32
        $btn.Location = New-Object System.Drawing.Point(0, 22)
        $h.Controls.Add($btn)
    })

    # --- 2. arranque
    [void](Nueva-FilaAjustes $pila 'Abrir al iniciar con Windows' 'Marea se abre sola cuando prendes la PC.' 160 {
        param($h)
        $tg = New-ToggleAjuste $h $script:ArranqueApp 0 {
            param($activo)
            $script:ArranqueApp = [bool]$activo
            Set-ArranqueApp $script:ArranqueApp
            Guardar-Ajustes
        }
        $tg.Location = New-Object System.Drawing.Point(0, 19)
    })

    # --- 3. admin
    [void](Nueva-FilaAjustes $pila 'Ejecutar como administrador' 'Hace falta para limpiar la cache del sistema, liberar memoria e instalar drivers.' 160 {
        param($h)
        $tg = New-ToggleAjuste $h $script:AdminApp 0 {
            param($activo)
            $script:AdminApp = [bool]$activo
            Guardar-Ajustes
            Mostrar-NotaReinicio
        }
        $tg.Location = New-Object System.Drawing.Point(0, 19)
    })

    # --- 4. sonidos
    [void](Nueva-FilaAjustes $pila 'Sonidos' 'Un aviso corto cuando termina una tarea larga.' 160 {
        param($h)
        $tg = New-ToggleAjuste $h $script:Sonidos 0 {
            param($activo)
            $script:Sonidos = [bool]$activo
            Guardar-Ajustes
            if ($script:Sonidos) { Play-Sonido }
        }
        $tg.Location = New-Object System.Drawing.Point(0, 19)
    })

    # --- 5. animaciones
    [void](Nueva-FilaAjustes $pila 'Animaciones' 'El agua, los peces y las ballenas. Desactívelas si el equipo va lento.' 160 {
        param($h)
        $tg = New-ToggleAjuste $h $script:Animaciones 0 {
            param($activo)
            $script:Animaciones = [bool]$activo
            Guardar-Ajustes
            if ($script:Animaciones) { Iniciar-Animaciones }
        }
        $tg.Location = New-Object System.Drawing.Point(0, 19)
    })

    # --- 6. tamano de ventana
    [void](Nueva-FilaAjustes $pila 'Tamaño de la ventana al abrir' 'Cómo desea que se abra Marea. Se aplica al reiniciar.' 250 {
        param($h)
        $cmb = New-Object System.Windows.Forms.ComboBox
        $cmb.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
        $cmb.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $cmb.BackColor = $C_CAMPO
        $cmb.ForeColor = $C_TEXTO
        $cmb.Font = New-Object System.Drawing.Font('Segoe UI', 10)
        $cmb.Size = New-Object System.Drawing.Size(250, 30)
        $cmb.Location = New-Object System.Drawing.Point(0, 22)
        $cmb.Tag = @('normal', 'grande', 'maximizada')
        [void]$cmb.Items.Add('Normal')
        [void]$cmb.Items.Add('Grande')
        [void]$cmb.Items.Add('Maximizada')
        $cmb.SelectedIndex = 0
        if ($script:VentanaApp -eq 'grande') { $cmb.SelectedIndex = 1 }
        if ($script:VentanaApp -eq 'maximizada') { $cmb.SelectedIndex = 2 }
        $cmb.add_SelectedIndexChanged({
            param($o, $e)
            try {
                $i = [int]$o.SelectedIndex
                $mapa = $o.Tag
                if ($i -lt 0 -or $null -eq $mapa -or $i -ge $mapa.Count) { return }
                $script:VentanaApp = [string]$mapa[$i]
                Guardar-Ajustes
                Mostrar-NotaReinicio
            } catch { }
        })
        $h.Controls.Add($cmb)
        $btn = New-Desplegable $cmb 250 32
        $btn.Location = New-Object System.Drawing.Point(0, 22)
        $h.Controls.Add($btn)
    })

    # --- 7. pestana al abrir
    [void](Nueva-FilaAjustes $pila 'Pestana al abrir' 'Con que seccion arranca Marea.' 250 {
        param($h)
        $cmb = New-Object System.Windows.Forms.ComboBox
        $cmb.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
        $cmb.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $cmb.BackColor = $C_CAMPO
        $cmb.ForeColor = $C_TEXTO
        $cmb.Font = New-Object System.Drawing.Font('Segoe UI', 10)
        $cmb.Size = New-Object System.Drawing.Size(250, 30)
        $cmb.Location = New-Object System.Drawing.Point(0, 22)
        $cmb.Tag = @('home', 'update', 'drivers', 'boost', 'tools', 'games')
        foreach ($vi in $script:Vistas) {
            if ($vi.Id -eq 'ajustes') { continue }
            [void]$cmb.Items.Add([string](T ([string]$vi.Titulo)))
        }
        $cmb.SelectedIndex = 0
        for ($k = 0; $k -lt $cmb.Tag.Count; $k++) {
            if ([string]$cmb.Tag[$k] -eq [string]$script:PestanaApp) { $cmb.SelectedIndex = $k }
        }
        $cmb.add_SelectedIndexChanged({
            param($o, $e)
            try {
                $i = [int]$o.SelectedIndex
                $mapa = $o.Tag
                if ($i -lt 0 -or $null -eq $mapa -or $i -ge $mapa.Count) { return }
                $script:PestanaApp = [string]$mapa[$i]
                Guardar-Ajustes
                Mostrar-NotaReinicio
            } catch { }
        })
        $h.Controls.Add($cmb)
        $btn = New-Desplegable $cmb 250 32
        $btn.Location = New-Object System.Drawing.Point(0, 22)
        $h.Controls.Add($btn)
    })

    # --- 8. filas de las tablas
    [void](Nueva-FilaAjustes $pila 'Filas de las tablas' 'Comodas o compactas (entran mas filas). Se aplica al reiniciar.' 250 {
        param($h)
        $cmb = New-Object System.Windows.Forms.ComboBox
        $cmb.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
        $cmb.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $cmb.BackColor = $C_CAMPO
        $cmb.ForeColor = $C_TEXTO
        $cmb.Font = New-Object System.Drawing.Font('Segoe UI', 10)
        $cmb.Size = New-Object System.Drawing.Size(250, 30)
        $cmb.Location = New-Object System.Drawing.Point(0, 22)
        $cmb.Tag = @('comodas', 'compactas')
        [void]$cmb.Items.Add('Comodas')
        [void]$cmb.Items.Add('Compactas')
        $cmb.SelectedIndex = 0
        if ($script:FilasApp -eq 'compactas') { $cmb.SelectedIndex = 1 }
        $cmb.add_SelectedIndexChanged({
            param($o, $e)
            try {
                $i = [int]$o.SelectedIndex
                $mapa = $o.Tag
                if ($i -lt 0 -or $null -eq $mapa -or $i -ge $mapa.Count) { return }
                $script:FilasApp = [string]$mapa[$i]
                Guardar-Ajustes
                Mostrar-NotaReinicio
            } catch { }
        })
        $h.Controls.Add($cmb)
        $btn = New-Desplegable $cmb 250 32
        $btn.Location = New-Object System.Drawing.Point(0, 22)
        $h.Controls.Add($btn)
    })

    # --- 9. refresco de la RAM
    [void](Nueva-FilaAjustes $pila 'Actualizar la RAM cada' 'Vuelve a leer la RAM libre cada tanto, sin apretar nada.' 250 {
        param($h)
        $cmb = New-Object System.Windows.Forms.ComboBox
        $cmb.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
        $cmb.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $cmb.BackColor = $C_CAMPO
        $cmb.ForeColor = $C_TEXTO
        $cmb.Font = New-Object System.Drawing.Font('Segoe UI', 10)
        $cmb.Size = New-Object System.Drawing.Size(250, 30)
        $cmb.Location = New-Object System.Drawing.Point(0, 22)
        $cmb.Tag = @('0', '30', '60', '300')
        [void]$cmb.Items.Add('Apagado')
        [void]$cmb.Items.Add('30 segundos')
        [void]$cmb.Items.Add('1 minuto')
        [void]$cmb.Items.Add('5 minutos')
        $cmb.SelectedIndex = 0
        for ($k = 0; $k -lt $cmb.Tag.Count; $k++) {
            if ([string]$cmb.Tag[$k] -eq [string]$script:RefrescoApp) { $cmb.SelectedIndex = $k }
        }
        $cmb.add_SelectedIndexChanged({
            param($o, $e)
            try {
                $i = [int]$o.SelectedIndex
                $mapa = $o.Tag
                if ($i -lt 0 -or $null -eq $mapa -or $i -ge $mapa.Count) { return }
                $script:RefrescoApp = [string]$mapa[$i]
                Guardar-Ajustes
                Iniciar-RefrescoAuto
            } catch { }
        })
        $h.Controls.Add($cmb)
        $btn = New-Desplegable $cmb 250 32
        $btn.Location = New-Object System.Drawing.Point(0, 22)
        $h.Controls.Add($btn)
    })

    # --- 10. aviso de Windows
    [void](Nueva-FilaAjustes $pila 'Aviso de Windows al terminar' 'Una notificacion del sistema cuando termina una tarea larga.' 160 {
        param($h)
        $tg = New-ToggleAjuste $h $script:AvisoApp 0 {
            param($activo)
            $script:AvisoApp = [bool]$activo
            Guardar-Ajustes
        }
        $tg.Location = New-Object System.Drawing.Point(0, 19)
    })

    # --- 11. informe
    [void](Nueva-FilaAjustes $pila 'Guardar un informe del PC' 'Un archivo de texto con lo que Marea midio. No cambia nada.' 190 {
        param($h)
        $btn = New-Boton 'Guardar informe' 190
        $btn.Location = New-Object System.Drawing.Point(0, 22)
        $btn.add_Click({ Exportar-Informe })
        $h.Controls.Add($btn)
    })

    # --- 12. historial de uso
    [void](Nueva-FilaAjustes $pila 'Borrar el historial de uso' 'Borra lo medido de uso y empieza de cero. No toca tus apps.' 190 {
        param($h)
        $btn = New-Boton 'Borrar historial' 190
        $btn.Location = New-Object System.Drawing.Point(0, 22)
        $btn.add_Click({ Borrar-HistorialUso })
        $h.Controls.Add($btn)
    })

    # --- 13. version
    [void](Nueva-FilaAjustes $pila 'Version de la app' 'La versión de Marea instalada en este equipo.' 160 {
        param($h)
        $lbl = New-Object System.Windows.Forms.Label
        $lbl.Text = $script:VersionApp
        $lbl.Font = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
        $lbl.ForeColor = $C_ACENTO
        $lbl.AutoSize = $false
        $lbl.Location = New-Object System.Drawing.Point(0, 26)
        $lbl.Size = New-Object System.Drawing.Size(160, 24)
        $h.Controls.Add($lbl)
    })

    # Red de seguridad: si alguna fila no se pudo crear, que se vea el aviso
    # en vez de una pantalla vacia.
    try {
        if ([int]$pila.Controls.Count -lt 13) {
            $aviso = New-Object System.Windows.Forms.Label
            $aviso.Text = ('Faltan opciones en esta pantalla (' + [int]$pila.Controls.Count + ' de 13). Avisale a quien te paso Marea.')
            $aviso.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
            $aviso.ForeColor = $C_ROJO
            $aviso.AutoSize = $false
            $aviso.Location = New-Object System.Drawing.Point(46, 4)
            $aviso.Size = New-Object System.Drawing.Size(620, 22)
            $cuerpo.Controls.Add($aviso)
            $aviso.BringToFront()
        }
    } catch { }

    $v.Controls.Add($t)
    return $v
}

# ---------------------------------------------------------------------
#  Update: buscar, descargar e instalar drivers de Windows Update.
# ---------------------------------------------------------------------
$script:SesionUpdate = $null
$script:ColaUpdate = @()
$script:IndiceCola = 0
$script:ResUpdate = @()
$script:Instalando = $false
$script:HayActualizaciones = $false

function Get-TextoHResult {
    param([int]$Codigo)
    $h = ('0x{0:X8}' -f ([int64]$Codigo -band 0xFFFFFFFFL))
    $mapa = @{
        '0x80070005' = 'Windows no dio permiso: hace falta ejecutar como administrador.'
        '0x80240017' = 'Esa actualización no aplica a este equipo.'
        '0x80246007' = 'No se termino de descargar.'
        '0x8024402C' = 'No se pudo conectar con Windows Update.'
        '0x800F0247' = 'El driver no es compatible con este equipo.'
        '0x80248007' = 'Windows Update no encontró la actualización.'
        '0x80070490' = 'Ese elemento ya no existe.'
        '0x800F081F' = 'Windows no tiene el paquete necesario.'
        '0x8024000B' = 'Windows no pudo procesar la actualización.'
    }
    if ($mapa.ContainsKey($h)) { return ($mapa[$h] + ' (' + $h + ')') }
    return ('Codigo ' + $h)
}

function Get-DatosUpdate {
    $filas = New-Object System.Collections.ArrayList
    $ofertas = New-Object System.Collections.ArrayList
    $falla = ''
    $global:Sesion = $null
    $global:Ofertas = @()
    try {
        $global:Sesion = New-Object -ComObject Microsoft.Update.Session
        $buscador = $global:Sesion.CreateUpdateSearcher()
        $resultado = $buscador.Search("IsInstalled=0 and Type='Driver'")
        $vistos = @{}
        $lista = New-Object System.Collections.ArrayList
        $i = 0
        foreach ($u in $resultado.Updates) {
            $titulo = [string]$u.Title
            $clave = ($titulo.ToLower() -replace '\s+', ' ').Trim()
            if ($vistos.ContainsKey($clave)) { continue }
            $vistos[$clave] = 1
            [void]$lista.Add($u)
            $fecha = ''
            try {
                if ($null -ne $u.DriverVerDate) {
                    $dt = [datetime]$u.DriverVerDate
                    if ($dt.Year -ge 1990 -and $dt.Year -le 2100) { $fecha = $dt.ToString('yyyy-MM-dd') }
                }
            } catch { }
            $tam = [int64]0
            try { $tam = [int64]$u.MaxDownloadSize } catch { }
            $modelo = ''
            try { $modelo = [string]$u.DriverModel } catch { }
            $hardware = ''
            try { $hardware = [string]$u.DriverHardwareID } catch { }
            [void]$ofertas.Add([pscustomobject]@{
                Indice = $i
                Titulo = $titulo
                Fabricante = [string]$u.DriverManufacturer
                Modelo = $modelo
                Clase = [string]$u.DriverClass
                Fecha = $fecha
                Tamano = $tam
                Hardware = $hardware
            })
            $i = $i + 1
        }
        $global:Ofertas = @($lista)
    } catch {
        $falla = $_.Exception.Message
    }

    $dispositivos = New-Object System.Collections.ArrayList
    try {
        $listaDev = Get-CimInstance -ClassName Win32_PnPSignedDriver -ErrorAction Stop
        foreach ($d in $listaDev) {
            $nombre = [string]$d.DeviceName
            if ([string]::IsNullOrWhiteSpace($nombre)) { continue }
            $fecha = ''
            try {
                if ($null -ne $d.DriverDate) {
                    $dt = [datetime]$d.DriverDate
                    if ($dt.Year -ge 1990 -and $dt.Year -le 2100) { $fecha = $dt.ToString('yyyy-MM-dd') }
                }
            } catch { }
            $hw = ''
            try { if ($d.HardwareID) { $hw = [string]([string[]]$d.HardwareID)[0] } } catch { }
            [void]$dispositivos.Add([pscustomobject]@{
                Nombre = $nombre
                Clase = [string]$d.DeviceClass
                Version = [string]$d.DriverVersion
                Fecha = $fecha
                Hardware = $hw
            })
        }
    } catch { }

    function Normalizar {
        param([string]$t)
        $x = ([string]$t).ToLower()
        $x = $x -replace '\(r\)', ''
        $x = $x -replace '\(tm\)', ''
        $x = $x -replace '[^a-z0-9]+', ' '
        return $x.Trim()
    }

    $usadas = @{}
    foreach ($dev in $dispositivos) {
        $nombreDev = Normalizar $dev.Nombre
        $mejor = $null
        foreach ($o in $ofertas) {
            if ($usadas.ContainsKey($o.Indice)) { continue }
            $tituloN = Normalizar $o.Titulo
            $coreN = $tituloN
            $posFor = $tituloN.IndexOf('for ')
            if ($posFor -ge 0) { $coreN = $tituloN.Substring($posFor + 4).Trim() }
            $coincide = $false
            if ($nombreDev.Length -ge 6) {
                if ($tituloN.Contains($nombreDev)) { $coincide = $true }
                if (-not $coincide -and $coreN.Length -ge 6) {
                    if ($coreN.StartsWith($nombreDev) -or $nombreDev.StartsWith($coreN)) { $coincide = $true }
                }
                if (-not $coincide -and $coreN.Length -ge 12 -and $nombreDev.Contains($coreN)) { $coincide = $true }
                if (-not $coincide -and $nombreDev.Length -ge 12 -and $coreN.Contains($nombreDev)) { $coincide = $true }
            }
            if (-not $coincide -and -not [string]::IsNullOrWhiteSpace($o.Modelo)) {
                $modN = Normalizar $o.Modelo
                if ($modN.Length -ge 6 -and $nombreDev.Contains($modN)) { $coincide = $true }
            }
            if (-not $coincide -and -not [string]::IsNullOrWhiteSpace($o.Hardware) -and -not [string]::IsNullOrWhiteSpace($dev.Hardware)) {
                if ($dev.Hardware.ToLower().Contains($o.Hardware.ToLower())) { $coincide = $true }
            }
            if ($coincide) { $mejor = $o; break }
        }
        if ($null -ne $mejor) {
            $usadas[$mejor.Indice] = 1
            [void]$filas.Add([pscustomobject]@{
                Dispositivo = $dev.Nombre
                Clase = $dev.Clase
                Version = $dev.Version
                Fecha = $dev.Fecha
                Actualizacion = $mejor.Titulo
                Tamano = [int64]$mejor.Tamano
                Indice = [int]$mejor.Indice
                Tiene = $true
            })
        }
    }
    foreach ($o in $ofertas) {
        if ($usadas.ContainsKey($o.Indice)) { continue }
        [void]$filas.Add([pscustomobject]@{
            Dispositivo = $o.Titulo
            Clase = $o.Clase
            Version = ''
            Fecha = $o.Fecha
            Actualizacion = $o.Titulo
            Tamano = [int64]$o.Tamano
            Indice = [int]$o.Indice
            Tiene = $true
        })
    }
    $ordenadas = @($filas | Sort-Object -Property @{ Expression = { if ($_.Tiene) { 0 } else { 1 } } }, @{ Expression = { $_.Dispositivo } })
    return [pscustomobject]@{ Filas = @($ordenadas); Ofertas = @($ofertas); Dispositivos = $dispositivos.Count; Error = $falla }
}

function Get-AplicarUpdate {
    param([int]$Indice)
    $r = [pscustomobject]@{ Indice = $Indice; Estado = 'error'; Codigo = 0; Mensaje = 'No habia nada para instalar.'; Reiniciar = $false }
    try {
        if ($null -eq $global:Ofertas) { return $r }
        if ($Indice -lt 0 -or $Indice -ge $global:Ofertas.Count) { return $r }
        $u = $global:Ofertas[$Indice]
        $col = New-Object -ComObject Microsoft.Update.UpdateColl
        [void]$col.Add($u)
        try { if (-not $u.EulaAccepted) { $u.AcceptEula() } } catch { }
        $desc = $global:Sesion.CreateUpdateDownloader()
        $desc.Updates = $col
        $rd = $desc.Download()
        if ([int]$rd.ResultCode -ne 2 -and [int]$rd.ResultCode -ne 3) {
            $r.Estado = 'error'
            $r.Codigo = [int]$rd.HResult
            $r.Mensaje = 'No se pudo descargar.'
            return $r
        }
        $inst = $global:Sesion.CreateUpdateInstaller()
        $inst.Updates = $col
        $ri = $inst.Install()
        $r.Codigo = [int]$ri.HResult
        try { $r.Reiniciar = [bool]$ri.RebootRequired } catch { }
        if ([int]$ri.ResultCode -eq 2) { $r.Estado = 'instalado'; $r.Mensaje = '' }
        elseif ([int]$ri.ResultCode -eq 3) { $r.Estado = 'parcial'; $r.Mensaje = 'Se instalo con avisos.' }
        else { $r.Estado = 'error'; $r.Mensaje = 'No se pudo instalar.' }
    } catch {
        $r.Estado = 'error'
        $r.Mensaje = $_.Exception.Message
        try { $r.Codigo = [int]$_.Exception.HResult } catch { }
    }
    return $r
}

function Reiniciar-ComoAdmin {
    try {
        if ($script:SoyExe) {
            Start-Process -FilePath ([string]$script:RutaPs1) -Verb RunAs -ErrorAction Stop
        } else {
            $argumentos = '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + [string]$script:RutaPs1 + '"'
            Start-Process -FilePath 'powershell.exe' -ArgumentList $argumentos -Verb RunAs -ErrorAction Stop
        }
        try { $form.Close() } catch { }
    } catch {
        $script:lblUpEstado.Text = 'No se pudo pedir permiso de administrador. Si cancelaste el aviso de Windows, puede intentarlo otra vez.'
        $script:lblUpEstado.ForeColor = $C_ROJO
    }
}

function Actualizar-BotonAdmin {
    if ($script:EsAdmin) {
        $script:btnUpAdmin.Visible = $false
    } else {
        $script:btnUpAdmin.Visible = $true
        $script:btnUpAdmin.Text = 'Reiniciar como administrador'
    }
    if ($null -ne $script:btnUpInstalar) {
        $script:btnUpInstalar.Enabled = [bool]$script:HayActualizaciones
    }
}

function Test-WindowsUpdate {
    try {
        $svc = Get-Service -Name 'wuauserv' -ErrorAction Stop
        if ([string]$svc.StartType -eq 'Disabled') { return 'desactivado' }
        return 'ok'
    } catch { return 'falta' }
}

function Cargar-Update {
    if ($script:Cargando -or $script:Instalando) { return }
    $wu = Test-WindowsUpdate
    if ($wu -ne 'ok') {
        if ($wu -eq 'desactivado') { $script:lblUpEstado.Text = 'Windows Update está desactivado en este equipo, así que no puedo buscar actualizaciones aquí. Use la sección Controladores para ver qué falta y buscarlo en el catálogo de Microsoft.' }
        else { $script:lblUpEstado.Text = 'Este Windows no trae Windows Update (pasa en versiones modificadas). Use la sección Controladores para ver qué falta y buscarlo en el catálogo de Microsoft.' }
        $script:lblUpEstado.ForeColor = $C_NARANJO
        return
    }
    $script:lblUpEstado.Text = 'Buscando todos los drivers del equipo... puede tardar un minuto.'
    $script:lblUpEstado.ForeColor = $C_TEXTO2
    if ($null -ne $script:btnUpBuscar) {
        $script:btnUpBuscar.Text = 'Buscando...'
        $script:btnUpBuscar.Enabled = $false
        $script:btnUpBuscar.Visible = $false
    }
    $script:gridUpOfertas.Rows.Clear()
    $script:HayActualizaciones = $false
    if ($null -ne $script:btnUpInstalar) { $script:btnUpInstalar.Enabled = $false }
    $codigo = (Get-Definicion @('Get-DatosUpdate')) + "`r`nGet-DatosUpdate"
    $script:Cargando = $true
    $script:BuscarDriversActivo = $true
    $fin = {
        param($salida)
        $script:Cargando = $false
        $script:BuscarDriversActivo = $false
        if ($null -ne $script:btnUpBuscar) {
            $script:btnUpBuscar.Text = 'Buscar de nuevo'
            $script:btnUpBuscar.Enabled = $true
            $script:btnUpBuscar.Visible = $true
        }
        $datos = $null
        try { $datos = @($salida)[0] } catch { $datos = $null }
        if ($null -eq $datos) {
            $script:lblUpEstado.Text = 'No pude leer los drivers del equipo.'
            $script:lblUpEstado.ForeColor = $C_ROJO
            return
        }
        $script:gridUpOfertas.Rows.Clear()
        $n = 0
        $conUpdate = 0
        foreach ($f in $datos.Filas) {
            $i = $script:gridUpOfertas.Rows.Add()
            $r = $script:gridUpOfertas.Rows[$i]
            $r.Tag = $f
            if ($f.Tiene) {
                $r.Cells['Instalar'].Value = $false
                $r.Cells['Actualizacion'].Value = [string]$f.Actualizacion
                if ([int64]$f.Tamano -gt 0) { $r.Cells['Tamano'].Value = (Format-Tamano ([int64]$f.Tamano)) } else { $r.Cells['Tamano'].Value = '' }
                $conUpdate = $conUpdate + 1
            } else {
                $r.Cells['Instalar'].ReadOnly = $true
                $r.Cells['Instalar'].Value = $false
                $r.Cells['Actualizacion'].Value = ''
                $r.Cells['Tamano'].Value = ''
            }
            $r.Cells['Dispositivo'].Value = [string]$f.Dispositivo
            $r.Cells['DClase'].Value = [string]$f.Clase
            $r.Cells['Version'].Value = [string]$f.Version
            $r.Cells['Fecha'].Value = [string]$f.Fecha
            $r.Cells['Resultado'].Value = ''
            $n = $n + 1
        }
        $script:HayActualizaciones = ($conUpdate -gt 0)
        Actualizar-BotonAdmin
        if (-not [string]::IsNullOrWhiteSpace([string]$datos.Error)) {
            $script:lblUpEstado.Text = (TF 'No pude consultar Windows Update: {0}' ([string]$datos.Error))
            $script:lblUpEstado.ForeColor = $C_ROJO
        } elseif ($n -eq 0) {
            $script:lblUpEstado.Text = 'Windows Update no ofrece ninguna actualización de driver para este equipo: no hay nada para instalar.'
            $script:lblUpEstado.ForeColor = $C_TEXTO2
        } elseif ($conUpdate -eq 0) {
            $script:lblUpEstado.Text = (TF 'Listo: {0} dispositivos revisados. Windows Update no ofrece ninguna actualización de driver para este equipo.' $n)
            $script:lblUpEstado.ForeColor = $C_TEXTO2
        } else {
            $script:lblUpEstado.Text = (TF 'Listo: {0} dispositivos revisados y {1} con actualización disponible (marcados arriba). Marque los que desee y pulse Descargar e instalar.' $n $conUpdate)
            $script:lblUpEstado.ForeColor = $C_TEXTO
        }
    }
    $ok = Ejecutar-Update $codigo $fin
    if (-not $ok) {
        $script:Cargando = $false
        $script:BuscarDriversActivo = $false
        if ($null -ne $script:btnUpBuscar) {
            $script:btnUpBuscar.Text = 'Buscar actualizaciones'
            $script:btnUpBuscar.Enabled = $true
            $script:btnUpBuscar.Visible = $true
        }
        $script:lblUpEstado.Text = 'Hay otra tarea en curso. Intente de nuevo en unos segundos.'
        $script:lblUpEstado.ForeColor = $C_TEXTO2
        return
    }
    $script:Cargada['update'] = $true
}

function Instalar-Marcados {
    if ($script:Cargando -or $script:Instalando) { return }
    if (-not $script:EsAdmin) {
        $script:lblUpEstado.Text = 'Instalar drivers necesita permiso de administrador. Use el botón Reiniciar como administrador e inténtelo de nuevo.'
        $script:lblUpEstado.ForeColor = $C_ROJO
        return
    }
    $elegidos = @()
    foreach ($r in $script:gridUpOfertas.Rows) {
        $o = $r.Tag
        if ($null -eq $o) { continue }
        $marca = $false
        try { $marca = [bool]$r.Cells['Instalar'].Value } catch { $marca = $false }
        if ($marca) { $elegidos += [int]$o.Indice }
    }
    if ($elegidos.Count -eq 0) {
        $script:lblUpEstado.Text = 'No marcaste ninguna actualización.'
        $script:lblUpEstado.ForeColor = $C_TEXTO2
        return
    }
    $pregunta = 'Se van a descargar e instalar ' + $elegidos.Count + ' driver(s) desde Windows Update.' + [char]13 + [char]10 + [char]13 + [char]10 + 'Puede pedir reiniciar el equipo. No apagues la PC mientras instala.' + [char]13 + [char]10 + [char]13 + [char]10 + '¿Desea continuar?'
    $resp = [System.Windows.Forms.MessageBox]::Show($pregunta, 'Marea', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
    if ($resp -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    if (-not (Confirmar-PuntoRestauracion 'antes de instalar controladores' $script:lblUpEstado)) { return }
    $script:ColaUpdate = $elegidos
    $script:IndiceCola = 0
    $script:ResUpdate = @()
    $script:Instalando = $true
    $script:BuscarDriversActivo = $true
    $script:btnUpInstalar.Enabled = $false
    $script:btnUpBuscar.Enabled = $false
    Procesar-ColaUpdate
}

function Procesar-ColaUpdate {
    if ($script:IndiceCola -ge $script:ColaUpdate.Count) { Terminar-ColaUpdate; return }
    $idx = [int]$script:ColaUpdate[$script:IndiceCola]
    $total = $script:ColaUpdate.Count
    $hecho = $script:IndiceCola + 1
    $script:lblUpEstado.Text = (TF 'Descargando e instalando {0} de {1}...' $hecho $total)
    $script:lblUpEstado.ForeColor = $C_TEXTO2
    $codigo = (Get-Definicion @('Get-AplicarUpdate')) + "`r`nGet-AplicarUpdate -Indice " + $idx
    $fin = {
        param($salida)
        $r = $null
        try { $r = @($salida)[0] } catch { $r = $null }
        if ($null -ne $r) {
            $script:ResUpdate += $r
            foreach ($fila in $script:gridUpOfertas.Rows) {
                $o = $fila.Tag
                if ($null -eq $o) { continue }
                if ([int]$o.Indice -ne [int]$r.Indice) { continue }
                if ([string]$r.Estado -eq 'instalado') { $fila.Cells['Resultado'].Value = (T 'Instalado') }
                elseif ([string]$r.Estado -eq 'parcial') { $fila.Cells['Resultado'].Value = 'Instalado con avisos' }
                elseif ([string]$r.Estado -eq 'error') { $fila.Cells['Resultado'].Value = ('Fallo: ' + (Get-TextoHResult ([int]$r.Codigo))) }
                else { $fila.Cells['Resultado'].Value = [string]$r.Mensaje }
                if ($r.Reiniciar) { $fila.Cells['Resultado'].Value = [string]$fila.Cells['Resultado'].Value + ' (pide reiniciar)' }
            }
        }
        $script:IndiceCola = $script:IndiceCola + 1
        Procesar-ColaUpdate
    }
    $ok = Ejecutar-Update $codigo $fin
    if (-not $ok) {
        $script:Instalando = $false
        $script:BuscarDriversActivo = $false
        $script:btnUpInstalar.Enabled = $true
        $script:btnUpBuscar.Enabled = $true
        $script:lblUpEstado.Text = 'Se corto la cola de instalacion. Intente de nuevo.'
        $script:lblUpEstado.ForeColor = $C_ROJO
    }
}

function Terminar-ColaUpdate {
    $script:Instalando = $false
    $script:BuscarDriversActivo = $false
    $script:btnUpBuscar.Enabled = $true
    $script:HayActualizaciones = $false
    foreach ($fila in $script:gridUpOfertas.Rows) {
        $o = $fila.Tag
        if ($null -eq $o) { continue }
        if ($o.Tiene) { $script:HayActualizaciones = $true }
    }
    Actualizar-BotonAdmin
    $ok = 0
    $mal = 0
    $reiniciar = $false
    $fallas = @()
    foreach ($r in $script:ResUpdate) {
        if ([string]$r.Estado -eq 'instalado' -or [string]$r.Estado -eq 'parcial') { $ok = $ok + 1 }
        else {
            $mal = $mal + 1
            $fallas += (Get-TextoHResult ([int]$r.Codigo))
        }
        if ($r.Reiniciar) { $reiniciar = $true }
    }
    $txt = (TF 'Listo: {0} instalado(s)' $ok)
    if ($mal -gt 0) {
        $txt = $txt + ', ' + $mal + ' con problemas'
        if ($fallas.Count -gt 0) { $txt = $txt + ' (' + $fallas[0] + ')' }
    }
    if ($reiniciar) { $txt = $txt + '. Windows pide reiniciar el equipo.' }
    $script:lblUpEstado.Text = $txt
    if ($mal -gt 0) { $script:lblUpEstado.ForeColor = $C_ROJO } else { $script:lblUpEstado.ForeColor = $C_TEXTO }
    Avisar-Fin $txt
}

function New-VistaUpdate {
    $v = New-Vista 'update'
    $t = New-Object System.Windows.Forms.TableLayoutPanel
    $t.Dock = [System.Windows.Forms.DockStyle]::Fill
    $t.ColumnCount = 1
    $t.RowCount = 6
    $t.BackColor = $C_FONDO
    Add-Columna $t 'pct' 100
    Add-Fila $t 'abs' 108
    Add-Fila $t 'abs' 220
    Add-Fila $t 'abs' 40
    Add-Fila $t 'abs' 46
    Add-Fila $t 'abs' 24
    Add-Fila $t 'pct' 100

    $enc = New-Encabezado 'Actualizaciones' 'Un botón: revisa todos los drivers del equipo y te dice cuales tienen actualizacion en Windows Update.'
    [void](Add-BotonMedir $enc { Cargar-Update })
    [void]$t.Controls.Add($enc, 0, 0)

    $hero = New-Object System.Windows.Forms.Panel
    $hero.Dock = [System.Windows.Forms.DockStyle]::Fill
    $hero.BackColor = $C_FONDO
    $script:picDelfines = Nueva-Animacion 'delfines'
    $hero.Controls.Add($script:picDelfines)
    $script:btnUpBuscar = New-BotonPrimario 'Buscar actualizaciones' 360 56
    $script:btnUpBuscar.add_Click({ Cargar-Update })
    $hero.Controls.Add($script:btnUpBuscar)
    $script:btnUpBuscar.BringToFront()
    Ubicar-En $hero $script:btnUpBuscar 'centro'
    [void]$t.Controls.Add($hero, 0, 1)

    $nota = New-Nota 'Windows Update solo ofrece los drivers que publica Microsoft: los de tarjeta de video (NVIDIA, AMD, Intel) casi nunca estan ahi, se bajan de la pagina del fabricante. Instalar necesita administrador y nada se instala sin que lo marques y confirmes.' 40
    [void]$t.Controls.Add($nota, 0, 2)

    $barra = New-Object System.Windows.Forms.Panel
    $barra.Dock = [System.Windows.Forms.DockStyle]::Fill
    $barra.BackColor = $C_FONDO
    $script:btnUpInstalar = New-Boton 'Descargar e instalar marcados' 250
    Set-BotonAcento $script:btnUpInstalar 9.5
    $script:btnUpInstalar.Location = New-Object System.Drawing.Point(34, 6)
    $script:btnUpInstalar.Size = New-Object System.Drawing.Size(250, 32)
    $script:btnUpInstalar.Enabled = $false
    $script:btnUpInstalar.add_Click({ Instalar-Marcados })
    $lblV = New-Object System.Windows.Forms.Label
    $lblV.Text = (T 'Driver de video oficial:')
    $lblV.Font = New-Object System.Drawing.Font('Segoe UI', 9)
    $lblV.ForeColor = $C_TEXTO2
    $lblV.AutoSize = $true
    $lblV.Location = New-Object System.Drawing.Point(302, 14)
    $barra.Controls.Add($lblV)
    $bNv = New-Boton 'NVIDIA' 96
    $bNv.Location = New-Object System.Drawing.Point(462, 6)
    $bNv.add_Click({ try { Start-Process 'https://www.nvidia.com/Download/index.aspx' } catch { } })
    $bAmd = New-Boton 'AMD' 96
    $bAmd.Location = New-Object System.Drawing.Point(566, 6)
    $bAmd.add_Click({ try { Start-Process 'https://www.amd.com/es/support' } catch { } })
    $bIntel = New-Boton 'Intel' 96
    $bIntel.Location = New-Object System.Drawing.Point(670, 6)
    $bIntel.add_Click({ try { Start-Process 'https://www.intel.com/content/www/us/en/support/detect.html' } catch { } })
    $script:btnUpAdmin = New-Boton 'Reiniciar como administrador' 220
    $script:btnUpAdmin.Location = New-Object System.Drawing.Point(790, 6)
    $script:btnUpAdmin.add_Click({ Reiniciar-ComoAdmin })
    $script:btnUpAdmin.Visible = $false
    $barra.Controls.Add($script:btnUpInstalar)
    $barra.Controls.Add($bNv)
    $barra.Controls.Add($bAmd)
    $barra.Controls.Add($bIntel)
    $barra.Controls.Add($script:btnUpAdmin)
    [void]$t.Controls.Add($barra, 0, 3)

    $script:lblUpEstado = New-Object System.Windows.Forms.Label
    $script:lblUpEstado.Text = 'Todavía no buscaste nada.'
    $script:lblUpEstado.Font = New-Object System.Drawing.Font('Segoe UI', 9)
    $script:lblUpEstado.ForeColor = $C_TEXTO2
    $script:lblUpEstado.AutoSize = $false
    $script:lblUpEstado.Location = New-Object System.Drawing.Point(24, 2)
    $script:lblUpEstado.Size = New-Object System.Drawing.Size(900, 20)
    $script:lblUpEstado.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    [void]$t.Controls.Add($script:lblUpEstado, 0, 4)

    $script:gridUpOfertas = New-Grilla
    [void]$script:gridUpOfertas.Columns.Add((Add-Col 'Instalar' '' 52 'check' $mCen))
    [void]$script:gridUpOfertas.Columns.Add((Add-Col 'Dispositivo' 'Dispositivo' 250 'text' $mIzq))
    [void]$script:gridUpOfertas.Columns.Add((Add-Col 'DClase' 'Clase' 80 'text' $mIzq))
    [void]$script:gridUpOfertas.Columns.Add((Add-Col 'Version' 'Driver instalado' 106 'text' $mIzq))
    [void]$script:gridUpOfertas.Columns.Add((Add-Col 'Fecha' 'Fecha' 68 'text' $mIzq))
    [void]$script:gridUpOfertas.Columns.Add((Add-Col 'Actualizacion' 'Actualizacion' 172 'text' $mIzq))
    [void]$script:gridUpOfertas.Columns.Add((Add-Col 'Tamano' 'Tamaño' 62 'text' $mDer))
    [void]$script:gridUpOfertas.Columns.Add((Add-Col 'Resultado' 'Resultado' 96 'text' $mIzq))
    $script:gridUpOfertas.Columns['Dispositivo'].AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
    Add-CasillaOscura $script:gridUpOfertas 'Instalar' $C_ACENTO
    Add-GrillaConBarra $t $script:gridUpOfertas 0 5 34

    $v.Controls.Add($t)
    return $v
}

# ---------------------------------------------------------------------
#  Boost: limpiar cache de los programas y liberar memoria.
# ---------------------------------------------------------------------
function Get-ItemsBoost {
    $local = [string]$env:LOCALAPPDATA
    if ([string]::IsNullOrWhiteSpace($local)) {
        try { $local = [string][Environment]::GetFolderPath('LocalApplicationData') } catch { $local = '' }
    }
    if ([string]::IsNullOrWhiteSpace($local)) { $local = [string]$env:USERPROFILE }
    $temp = [string]$env:TEMP
    if ([string]::IsNullOrWhiteSpace($temp)) { $temp = (Join-Path $local 'Temp') }
    $items = @(
        @{ Id = 'temp'; Efecto = 'Sobras de programas. Se omiten los de las últimas 24 h.'; Nombre = 'Archivos temporales del usuario'; Detalle = '%TEMP%'; Admin = $false; Rutas = @($temp) },
        @{ Id = 'chrome'; Efecto = 'Se regenera solo. No borra contraseñas, historial ni sesiones.'; Nombre = 'Cache de Google Chrome'; Detalle = 'Cache, Code Cache y GPUCache'; Admin = $false; Rutas = @(
            (Join-Path $local 'Google\Chrome\User Data\*\Cache'),
            (Join-Path $local 'Google\Chrome\User Data\*\Code Cache'),
            (Join-Path $local 'Google\Chrome\User Data\*\GPUCache')) },
        @{ Id = 'edge'; Efecto = 'Se regenera solo. No borra contraseñas, historial ni sesiones.'; Nombre = 'Cache de Microsoft Edge'; Detalle = 'Cache, Code Cache y GPUCache'; Admin = $false; Rutas = @(
            (Join-Path $local 'Microsoft\Edge\User Data\*\Cache'),
            (Join-Path $local 'Microsoft\Edge\User Data\*\Code Cache'),
            (Join-Path $local 'Microsoft\Edge\User Data\*\GPUCache')) },
        @{ Id = 'brave'; Efecto = 'Se regenera solo. No borra contraseñas, historial ni sesiones.'; Nombre = 'Cache de Brave'; Detalle = 'Cache, Code Cache y GPUCache'; Admin = $false; Rutas = @(
            (Join-Path $local 'BraveSoftware\Brave-Browser\User Data\*\Cache'),
            (Join-Path $local 'BraveSoftware\Brave-Browser\User Data\*\Code Cache'),
            (Join-Path $local 'BraveSoftware\Brave-Browser\User Data\*\GPUCache')) },
        @{ Id = 'firefox'; Efecto = 'Se regenera solo. No borra contraseñas, historial ni sesiones.'; Nombre = 'Cache de Firefox'; Detalle = 'cache2 de cada perfil'; Admin = $false; Rutas = @(
            (Join-Path $local 'Mozilla\Firefox\Profiles\*\cache2')) },
        @{ Id = 'miniaturas'; Efecto = 'Windows las vuelve a crear al abrir las carpetas.'; Nombre = 'Miniaturas e iconos de Windows'; Detalle = 'Las que Explorer no este usando'; Admin = $false; Rutas = @(
            (Join-Path $local 'Microsoft\Windows\Explorer\thumbcache_*.db'),
            (Join-Path $local 'Microsoft\Windows\Explorer\iconcache_*.db')) },
        @{ Id = 'wer'; Efecto = 'Registros de fallos antiguos. No afecta a los programas.'; Nombre = 'Informes de errores de Windows'; Detalle = 'Carpeta del usuario'; Admin = $false; Rutas = @(
            (Join-Path $local 'Microsoft\Windows\WER\ReportArchive'),
            (Join-Path $local 'Microsoft\Windows\WER\ReportQueue'),
            (Join-Path $local 'Microsoft\Windows\WER\Temp')) },
        @{ Id = 'papelera'; Efecto = 'PERMANENTE: revise la Papelera antes de marcarla.'; Nombre = 'Papelera de reciclaje'; Detalle = 'Se vacia entera'; Admin = $false; Rutas = @() },
        @{ Id = 'temp_sys'; Efecto = 'Sobras del sistema. Se omiten las de las últimas 24 h.'; Nombre = 'Temporales del sistema'; Detalle = 'C:\Windows\Temp'; Admin = $true; Rutas = @('C:\Windows\Temp') },
        @{ Id = 'wu'; Efecto = 'Si hay una actualización pendiente, se descargará de nuevo.'; Nombre = 'Descargas de Windows Update'; Detalle = 'C:\Windows\SoftwareDistribution\Download'; Admin = $true; Rutas = @('C:\Windows\SoftwareDistribution\Download') },
        @{ Id = 'do'; Efecto = 'Copias de actualizaciones. Se descargan otra vez si hacen falta.'; Nombre = 'Cache de Optimizacion de entrega'; Detalle = 'C:\Windows\SoftwareDistribution\DeliveryOptimization'; Admin = $true; Rutas = @('C:\Windows\SoftwareDistribution\DeliveryOptimization') },
        @{ Id = 'wer_sys'; Efecto = 'Registros de fallos antiguos. No afecta al equipo.'; Nombre = 'Informes de errores del sistema'; Detalle = 'C:\ProgramData\Microsoft\Windows\WER'; Admin = $true; Rutas = @('C:\ProgramData\Microsoft\Windows\WER') }
    )
    return $items
}

function Get-DatosBoost {
    param([bool]$Borrar = $false, [string[]]$Solo = $null)
    # Recorre sin seguir enlaces ni uniones: nunca sale de la carpeta pedida.
    function Listar-Archivos {
        param([string]$Patron)
        $pila = New-Object System.Collections.Stack
        foreach ($raiz in @(Get-Item -Path $Patron -Force -ErrorAction SilentlyContinue)) { $pila.Push($raiz) }
        while ($pila.Count -gt 0) {
            $x = $pila.Pop()
            if ($x.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            if ($x.PSIsContainer) {
                foreach ($h in @(Get-ChildItem -LiteralPath $x.FullName -Force -ErrorAction SilentlyContinue)) { $pila.Push($h) }
            } else {
                $x
            }
        }
    }
    $resultado = New-Object System.Collections.ArrayList
    foreach ($item in (Get-ItemsBoost)) {
        # Si se va a borrar, solo se tocan las categorias marcadas.
        if ($Borrar -and ($Solo -notcontains $item.Id)) { continue }
        $antes = [int64]0
        $borrado = [int64]0
        $fallos = 0
        $nota = ''
        if ($item.Id -eq 'papelera') {
            try {
                $shell = New-Object -ComObject Shell.Application
                $ns = $shell.NameSpace(10)
                foreach ($i in $ns.Items()) { $antes = $antes + [int64]$i.Size }
            } catch { }
            if ($Borrar -and $antes -gt 0) {
                try { Clear-RecycleBin -Force -ErrorAction Stop; $borrado = $antes } catch { $nota = 'Windows no dejo vaciar la papelera.' }
            }
        } else {
            foreach ($patron in $item.Rutas) {
                try {
                    $archivos = @(Listar-Archivos $patron)
                    foreach ($f in $archivos) {
                        # temporales recientes: puede haber un instalador usandolos
                        if ($item.Id -like 'temp*' -and $f.LastWriteTime -gt (Get-Date).AddHours(-24)) { continue }
                        $antes = $antes + [int64]$f.Length
                        if ($Borrar) {
                            try {
                                Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
                                $borrado = $borrado + [int64]$f.Length
                            } catch {
                                $fallos = $fallos + 1
                            }
                        }
                    }
                } catch { }
            }
        }
        [void]$resultado.Add([pscustomobject]@{
            Id = [string]$item.Id
            Nombre = [string]$item.Nombre
            Detalle = [string]$item.Detalle
            Admin = [bool]$item.Admin
            Antes = $antes
            Borrado = $borrado
            Fallos = $fallos
            Nota = $nota
        })
    }
    return [pscustomobject]@{ Items = @($resultado) }
}

function Pintar-Boost {
    param($Items, [string]$Estado)
    if ($null -ne $Items) {
        foreach ($r in $script:gridBoost.Rows) {
            $d = $r.Tag
            if ($null -eq $d) { continue }
            foreach ($x in $Items) {
                if ([string]$x.Id -ne [string]$d.Id) { continue }
                if ([int64]$x.Borrado -gt 0) {
                    $r.Cells['Tamano'].Value = (Format-Tamano ([int64]$x.Borrado))
                } else {
                    $r.Cells['Tamano'].Value = (Format-Tamano ([int64]$x.Antes))
                }
                if ([string]$x.Nota -ne '') { $r.Cells['Estado'].Value = [string]$x.Nota }
                elseif ($x.Fallos -gt 0) { $r.Cells['Estado'].Value = ([string]$x.Fallos + ' en uso') }
                else { $r.Cells['Estado'].Value = '' }
            }
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($Estado)) {
        $script:lblBoEstado.Text = $Estado
    }
}

function Cargar-Boost {
    if ($script:Cargando) { return }
    $script:Cargando = $true
    $script:lblBoEstado.Text = 'Calculando cuanto ocupa cada cosa...'
    $script:lblBoEstado.ForeColor = $C_TEXTO2
    $codigo = (Get-Definicion @('Get-ItemsBoost', 'Get-DatosBoost')) + "`r`nGet-DatosBoost -Borrar `$false"
    $fin = {
        param($salida)
        $script:Cargando = $false
        $datos = $null
        try { $datos = @($salida)[0] } catch { $datos = $null }
        if ($null -eq $datos) {
            $script:lblBoEstado.Text = 'No pude medir las carpetas.'
            $script:lblBoEstado.ForeColor = $C_ROJO
            return
        }
        $script:UltimoBoost = @($datos.Items)
        Pintar-Boost $script:UltimoBoost 'Listo. Marque lo que desea eliminar y pulse Limpiar selección.'
        $script:lblBoEstado.ForeColor = $C_TEXTO2
        Actualizar-Ram
        Cargar-Memoria
    }
    $ok = Iniciar-Trabajo $codigo $fin
    if (-not $ok) {
        $script:Cargando = $false
        $script:lblBoEstado.Text = 'Hay otra tarea en curso. Intente de nuevo en unos segundos.'
        return
    }
    $script:Cargada['boost'] = $true
}

function Limpiar-Boost {
    if ($script:Cargando) { return }
    $elegidos = @()
    foreach ($r in $script:gridBoost.Rows) {
        $d = $r.Tag
        if ($null -eq $d) { continue }
        $marca = $false
        try { $marca = [bool]$r.Cells['Limpiar'].Value } catch { $marca = $false }
        if ($marca) { $elegidos += [string]$d.Id }
    }
    if ($elegidos.Count -eq 0) {
        $script:lblBoEstado.Text = 'No hay nada marcado.'
        return
    }
    $detalle = @($script:gridBoost.Rows | Where-Object { $elegidos -contains [string]$_.Tag.Id } | ForEach-Object { '  - ' + $_.Tag.Nombre + ' (' + $_.Cells['Tamano'].Value + ')' }) -join "`r`n"
    $aviso = "Se eliminará de forma permanente solo lo que usted marcó:`r`n`r`n" + $detalle
    if ($elegidos -contains 'papelera') { $aviso += "`r`n`r`nATENCIÓN: los archivos de la Papelera no se podrán recuperar." }
    $r = [System.Windows.Forms.MessageBox]::Show(($aviso + "`r`n`r`n¿Desea continuar?"), 'Confirmar limpieza', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
    if ($r -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    $filtro = ''
    foreach ($e in $elegidos) { $filtro = $filtro + "'" + $e + "'," }
    $filtro = $filtro.TrimEnd(',')
    $script:Cargando = $true
    $script:PescaActiva = $true
    $script:PezTotal = 0
    $script:PezHechos = 0
    $script:PezFase = 0
    $script:lblBoEstado.Text = 'Limpiando...'
    $script:lblBoEstado.ForeColor = $C_TEXTO2
    if ($null -ne $script:btnBoLimpiar) {
        $script:btnBoLimpiar.Text = 'Limpiando...'
        $script:btnBoLimpiar.Enabled = $false
        $script:btnBoLimpiar.Visible = $false
    }
    $codigo = (Get-Definicion @('Get-ItemsBoost', 'Get-DatosBoost')) + "`r`nGet-DatosBoost -Borrar `$true -Solo @(" + $filtro + ")"
    $fin = {
        param($salida)
        $script:Cargando = $false
        if ($null -ne $script:btnBoLimpiar) {
            $script:btnBoLimpiar.Text = 'Limpiar seleccionados'
            $script:btnBoLimpiar.Enabled = $true
            $script:btnBoLimpiar.Visible = $true
        }
        $datos = $null
        try { $datos = @($salida)[0] } catch { $datos = $null }
        if ($null -eq $datos) {
            $script:PescaActiva = $false
            $script:lblBoEstado.Text = 'No pude completar la limpieza.'
            $script:lblBoEstado.ForeColor = $C_ROJO
            return
        }
        $total = [int64]0
        $fallos = 0
        $limpiados = 0
        $nombres = @()
        foreach ($x in $datos.Items) {
            $total = $total + [int64]$x.Borrado
            $fallos = $fallos + [int]$x.Fallos
            if ([int64]$x.Borrado -gt 0) {
                $limpiados = $limpiados + 1
                $nombres += [string]$x.Nombre
            }
            foreach ($r in $script:gridBoost.Rows) {
                $d = $r.Tag
                if ($null -eq $d) { continue }
                if ([string]$d.Id -ne [string]$x.Id) { continue }
                $r.Cells['Tamano'].Value = (Format-Tamano ([int64]$x.Borrado))
                if ([string]$x.Nota -ne '') { $r.Cells['Estado'].Value = [string]$x.Nota }
                elseif ([int]$x.Fallos -gt 0) { $r.Cells['Estado'].Value = ([string]$x.Fallos + ' en uso') }
                else { $r.Cells['Estado'].Value = 'Listo' }
            }
        }
        $txt = (TF 'Listo: se liberaron {0}.' (Format-Tamano $total))
        if ($fallos -gt 0) { $txt = $txt + ' ' + $fallos + ' archivo(s) estaban en uso y no se pudieron borrar.' }
        $script:PezTotalTexto = $txt
        $script:PescaActiva = $false
        Avisar-Fin $txt
        if ($limpiados -gt 0) {
            $script:PezHechos = 0
            $script:PezFase = 0
            $script:PezNombres = @($nombres)
            $ticks = 14
            try {
                $ticks = [int][Math]::Round(70 / $limpiados)
                if ($ticks -lt 5) { $ticks = 5 }
                if ($ticks -gt 14) { $ticks = 14 }
            } catch { $ticks = 14 }
            $script:PezPaso = 1.0 / $ticks
            $script:PezTotal = $limpiados
            $script:lblBoEstado.Text = 'Sacando los pescados...'
            $script:lblBoEstado.ForeColor = $C_TEXTO2
        } else {
            $script:lblBoEstado.Text = $txt
            $script:lblBoEstado.ForeColor = $C_TEXTO
        }
        Actualizar-Ram
    }
    $ok = Iniciar-Trabajo $codigo $fin
    if (-not $ok) {
        $script:Cargando = $false
        $script:PescaActiva = $false
        if ($null -ne $script:btnBoLimpiar) {
            $script:btnBoLimpiar.Text = 'Limpiar seleccionados'
            $script:btnBoLimpiar.Enabled = $true
            $script:btnBoLimpiar.Visible = $true
        }
        $script:lblBoEstado.Text = 'Hay otra tarea en curso. Intente de nuevo en unos segundos.'
    }
}

function Actualizar-Ram {
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $total = [double]$os.TotalVisibleMemorySize
        $libre = [double]$os.FreePhysicalMemory
        if ($total -le 0) { return }
        $usado = [Math]::Round((($total - $libre) / $total) * 100)
        $totalGb = [Math]::Round($total / 1048576, 1)
        $libreGb = [Math]::Round($libre / 1048576, 1)
        $ci = [System.Globalization.CultureInfo]::InvariantCulture
        $script:lblRam.Text = 'RAM: ' + $libreGb.ToString($ci) + ' GB libres de ' + $totalGb.ToString($ci) + ' GB (' + $usado + '% en uso).'
    } catch { }
}

function Get-MemoriaProcesos {
    $criticos = @('system', 'idle', 'registry', 'memory compression', 'csrss', 'wininit', 'winlogon', 'services', 'lsass', 'smss', 'fontdrvhost', 'dwm', 'svchost', 'explorer', 'audiodg', 'msmpeng')
    $sesion = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
    $grupos = @{}
    foreach ($p in [System.Diagnostics.Process]::GetProcesses()) {
        try {
            $nombre = [string]$p.ProcessName
            if ($p.SessionId -ne $sesion -or $p.Id -eq $PID -or $criticos -contains $nombre.ToLower()) { continue }
            $ws = [int64]$p.WorkingSet64
            if ($ws -le 0) { continue }
            if (-not $grupos.ContainsKey($nombre)) {
                $ruta = ''
                try { $ruta = [string]$p.MainModule.FileName } catch { $ruta = '' }
                $grupos[$nombre] = [pscustomobject]@{ Nombre = $nombre; Ids = @(); Antes = [int64]0; Ahora = [int64]0; Ruta = $ruta }
            }
            $grupos[$nombre].Ids += [int]$p.Id
            $grupos[$nombre].Antes += $ws
        } catch { }
    }
    return [pscustomobject]@{ Procesos = @($grupos.Values) }
}

function Liberar-RamProcesos {
    param([int[]]$Ids)
    # Solo actua sobre los procesos recibidos. No cierra ni borra nada.
    if (-not ('Marea.Nativa' -as [type])) {
        Add-Type -Namespace Marea -Name Nativa -MemberDefinition '[System.Runtime.InteropServices.DllImport("psapi.dll", SetLastError = true)] public static extern bool EmptyWorkingSet(System.IntPtr hProcess);'
    }
    $antes = @{}
    foreach ($id in $Ids) {
        try {
            $p = [System.Diagnostics.Process]::GetProcessById($id)
            $antes[$id] = [int64]$p.WorkingSet64
            [void][Marea.Nativa]::EmptyWorkingSet($p.Handle)
            $p.Dispose()
        } catch { }
    }
    Start-Sleep -Milliseconds 800
    $liberado = [int64]0
    foreach ($id in @($antes.Keys)) {
        try {
            $p = [System.Diagnostics.Process]::GetProcessById($id)
            $liberado += ($antes[$id] - [int64]$p.WorkingSet64)
            $p.Dispose()
        } catch { }
    }
    if ($liberado -lt 0) { $liberado = 0 }
    return [pscustomobject]@{ Liberado = $liberado }
}

$script:CacheIconosProc = @{}

function Get-IconoProceso {
    param([string]$Ruta, [string]$Nombre)
    $clave = ''
    if (-not [string]::IsNullOrWhiteSpace($Ruta)) { $clave = $Ruta.ToLower() }
    elseif (-not [string]::IsNullOrWhiteSpace($Nombre)) { $clave = ('proc:' + $Nombre.ToLower()) }
    if ($clave -eq '') { return $null }
    if ($script:CacheIconosProc.ContainsKey($clave)) { return $script:CacheIconosProc[$clave] }
    $bmp = $null
    try {
        if (-not [string]::IsNullOrWhiteSpace($Ruta) -and (Test-Path -LiteralPath $Ruta)) {
            $ic = [System.Drawing.Icon]::ExtractAssociatedIcon($Ruta)
            if ($null -ne $ic) {
                $bmp = New-Object System.Drawing.Bitmap(16, 16)
                $gr = [System.Drawing.Graphics]::FromImage($bmp)
                $gr.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                $gr.DrawIcon($ic, (New-Object System.Drawing.Rectangle(0, 0, 16, 16)))
                $gr.Dispose()
                $ic.Dispose()
            }
        }
    } catch { $bmp = $null }
    $script:CacheIconosProc[$clave] = $bmp
    return $bmp
}

function Mostrar-MemoriaProcesos {
    param($Procesos)
    if ($null -eq $script:gridMem) { return }
    $marcados = @($script:gridMem.Rows | Where-Object { [bool]$_.Cells['Marca'].Value } | ForEach-Object { [string]$_.Cells['Proceso'].Value })
    $previos = @{}
    foreach ($r in $script:gridMem.Rows) { $previos[[string]$r.Cells['Proceso'].Value] = [string]$r.Cells['Antes'].Value }
    $script:gridMem.Rows.Clear()
    foreach ($p in @($Procesos | Sort-Object -Property Antes -Descending | Select-Object -First 25)) {
        $i = $script:gridMem.Rows.Add()
        $r = $script:gridMem.Rows[$i]
        $r.Tag = $p
        $r.Cells['Marca'].Value = ($marcados -contains [string]$p.Nombre)
        $r.Cells['Proceso'].Value = [string]$p.Nombre
        $ico = $null
        try { $ico = Get-IconoProceso ([string]$p.Ruta) ([string]$p.Nombre) } catch { $ico = $null }
        if ($null -ne $ico) { $r.Cells['IconoMem'].Value = $ico }
        $r.Cells['Antes'].Value = (Format-Tamano ([int64]$p.Antes))
    }
}

function Cargar-Memoria {
    param([string]$Mensaje = '')
    if ($script:Cargando) { return }
    $script:Cargando = $true
    $script:MensajeMem = $Mensaje
    $script:lblMemEstado.Text = 'Leyendo la memoria en uso...'
    $script:lblMemEstado.ForeColor = $C_TEXTO2
    $codigo = (Get-Definicion @('Get-MemoriaProcesos')) + "`r`nGet-MemoriaProcesos"
    $fin = {
        param($salida)
        $script:Cargando = $false
        $datos = $null
        try { $datos = @($salida)[0] } catch { $datos = $null }
        if ($null -eq $datos) {
            $script:lblMemEstado.Text = 'No fue posible leer la memoria.'
            $script:lblMemEstado.ForeColor = $C_ROJO
            return
        }
        Mostrar-MemoriaProcesos $datos.Procesos
        if ($script:MensajeMem -ne '') { $script:lblMemEstado.Text = $script:MensajeMem }
        else { $script:lblMemEstado.Text = 'Marque los programas y pulse Liberar memoria. No se cierran; el efecto es temporal.' }
        $script:lblMemEstado.ForeColor = $C_TEXTO2
        Actualizar-Ram
    }
    if (-not (Iniciar-Trabajo $codigo $fin)) {
        $script:Cargando = $false
        $script:lblMemEstado.Text = 'Hay otra tarea en curso. Intente de nuevo en unos segundos.'
    }
}

function Liberar-Memoria {
    if ($script:Cargando) { return }
    [void]$script:gridMem.EndEdit()
    $ids = @($script:gridMem.Rows | Where-Object { [bool]$_.Cells['Marca'].Value } | ForEach-Object { $_.Tag.Ids })
    if ($ids.Count -eq 0) {
        $script:lblMemEstado.Text = 'Primero marque al menos un programa de la lista.'
        return
    }
    $script:Cargando = $true
    $script:MemActiva = $true
    $script:CuentaBocados = @($script:gridMem.Rows | Where-Object { [bool]$_.Cells['Marca'].Value }).Count
    $script:btnRam.Enabled = $false
    $script:lblMemEstado.Text = 'Liberando memoria...'
    $codigo = (Get-Definicion @('Liberar-RamProcesos')) + "`r`nLiberar-RamProcesos -Ids @(" + ($ids -join ',') + ")"
    $fin = {
        param($salida)
        $script:Cargando = $false
        $script:MemActiva = $false
        $script:btnRam.Enabled = $true
        $datos = $null
        try { $datos = @($salida)[0] } catch { $datos = $null }
        if ($null -eq $datos) {
            $script:lblMemEstado.Text = 'No fue posible liberar la memoria.'
            $script:lblMemEstado.ForeColor = $C_ROJO
            return
        }
        if ([int64]$datos.Liberado -gt 0) {
            try { $script:Bocados.Clear() } catch { }
            for ($kb = 0; $kb -lt $script:CuentaBocados; $kb++) {
                $ini = $script:PasoBallenas + 2 + ($kb * 4)
                [void]$script:Bocados.Add(@{ Inicio = $ini; Fin = ($ini + 26) })
            }
        }
        $txt = 'Se liberaron ' + (Format-Tamano ([int64]$datos.Liberado)) + ' de los programas marcados. El efecto es temporal.'
        Avisar-Fin $txt
        Cargar-Memoria $txt
    }
    if (-not (Iniciar-Trabajo $codigo $fin)) {
        $script:Cargando = $false
        $script:MemActiva = $false
        $script:btnRam.Enabled = $true
        $script:lblMemEstado.Text = 'Hay otra tarea en curso. Intente de nuevo en unos segundos.'
    }
}

# ---------------------------------------------------------------------
#  Drivers: todos los paquetes de la tienda y limpieza de repetidos.
# ---------------------------------------------------------------------
$script:PaquetesDrivers = @()
$script:CambiandoToggle = $false

function Get-DatosDrivers {
    $paquetes = New-Object System.Collections.ArrayList
    $falla = ''
    $texto = ''
    try {
        $exe = Join-Path $env:SystemRoot 'System32\pnputil.exe'
        $texto = (& $exe /enum-drivers 2>&1 | Out-String)
    } catch {
        $falla = $_.Exception.Message
    }
    $enUso = @{}
    $porInf = @{}
    try {
        $devs = Get-CimInstance -ClassName Win32_PnPSignedDriver -ErrorAction Stop
        foreach ($d in $devs) {
            $inf = [string]$d.InfName
            if ([string]::IsNullOrWhiteSpace($inf)) { continue }
            $clave = $inf.ToLower().Trim()
            $enUso[$clave] = $true
            $nombreDev = [string]$d.DeviceName
            if (-not [string]::IsNullOrWhiteSpace($nombreDev)) {
                if (-not $porInf.ContainsKey($clave)) { $porInf[$clave] = New-Object System.Collections.ArrayList }
                if (-not $porInf[$clave].Contains($nombreDev)) { [void]$porInf[$clave].Add($nombreDev) }
            }
        }
    } catch { }

    $bloques = New-Object System.Collections.ArrayList
    $actual = New-Object System.Collections.ArrayList
    foreach ($linea in ($texto -split "`r?`n")) {
        $t = $linea.Trim()
        if ($t -eq '') {
            if ($actual.Count -gt 0) {
                [void]$bloques.Add(@($actual))
                $actual.Clear()
            }
            continue
        }
        $m = [regex]::Match($t, ':\s*(.+)$')
        if ($m.Success) { [void]$actual.Add($m.Groups[1].Value.Trim()) }
    }
    if ($actual.Count -gt 0) { [void]$bloques.Add(@($actual)) }

    foreach ($b in $bloques) {
        $publicado = ''
        $original = ''
        $version = ''
        $fecha = ''
        foreach ($v in $b) {
            if ($publicado -eq '' -and $v -match '(?i)^oem\d+\.inf$') { $publicado = $v.ToLower(); continue }
            if ($original -eq '' -and $v -match '(?i)\.inf$') { $original = $v.ToLower(); continue }
            if ($v -match '^(\d{1,2}/\d{1,2}/\d{4})\s+(\d+(\.\d+){1,3})$') {
                if ($fecha -eq '') { $fecha = $Matches[1] }
                if ($version -eq '') { $version = $Matches[2] }
                continue
            }
            if ($fecha -eq '' -and $v -match '^\d{1,2}/\d{1,2}/\d{4}$') { $fecha = $v; continue }
            if ($version -eq '' -and $v -match '^\d+(\.\d+){1,3}$') { $version = $v; continue }
        }
        if ($publicado -eq '') { continue }
        $proveedor = ''
        $clase = ''
        if ($b.Count -gt 2) { $proveedor = [string]$b[2] }
        if ($b.Count -gt 3) { $clase = [string]$b[3] }
        $dispositivos = ''
        if ($porInf.ContainsKey($publicado)) { $dispositivos = (@($porInf[$publicado]) -join ', ') }
        [void]$paquetes.Add([pscustomobject]@{
            Publicado = $publicado
            Original = $original
            Proveedor = $proveedor
            Clase = $clase
            Version = $version
            Fecha = $fecha
            EnUso = $enUso.ContainsKey($publicado)
            Dispositivo = $dispositivos
        })
    }
    return [pscustomobject]@{ Paquetes = @($paquetes); Error = $falla }
}

function Borrar-Paquetes {
    param([string[]]$Infs)
    $res = New-Object System.Collections.ArrayList
    $exe = Join-Path $env:SystemRoot 'System32\pnputil.exe'
    foreach ($inf in $Infs) {
        $ok = $false
        $codigo = 0
        $txt = ''
        try {
            $salida = (& $exe /delete-driver $inf 2>&1 | Out-String)
            $txt = $salida.Trim()
            if ($LASTEXITCODE -eq 0) { $ok = $true } else { $codigo = [int]$LASTEXITCODE }
        } catch {
            $txt = $_.Exception.Message
        }
        [void]$res.Add([pscustomobject]@{ Inf = [string]$inf; Ok = $ok; Codigo = $codigo; Texto = $txt })
    }
    return [pscustomobject]@{ Resultados = @($res) }
}

function Get-TextoPnputil {
    param([int]$Codigo, [string]$Texto)
    $t = ([string]$Texto).ToLower()
    if ($t.Contains('0x80070005') -or $t.Contains('acceso denegado') -or $t.Contains('access is denied') -or $t.Contains('access denied')) { return 'Windows no dio permiso.' }
    if ($t.Contains('0x80070020') -or $t.Contains('en uso') -or $t.Contains('in use') -or $t.Contains('being used')) { return 'Ese driver esta en uso por un dispositivo.' }
    if ($t.Contains('0x80070490') -or $t.Contains('no se encuentra') -or $t.Contains('not found')) { return 'Ese paquete ya no existe.' }
    if ($Codigo -ne 0) { return ('Codigo ' + ('0x{0:X8}' -f ([int64]$Codigo -band 0xFFFFFFFFL))) }
    return ''
}

function Armar-Drivers {
    param($Paquetes)
    $grupos = @{}
    foreach ($p in $Paquetes) {
        $clave = ([string]$p.Original).ToLower() + '|' + ([string]$p.Clase).ToLower()
        if (-not $grupos.ContainsKey($clave)) { $grupos[$clave] = New-Object System.Collections.ArrayList }
        [void]$grupos[$clave].Add($p)
    }
    $salida = New-Object System.Collections.ArrayList
    # Si Windows no dijo cuales estan en uso, no se ofrece borrar ninguno.
    $hayDatosDeUso = (@($Paquetes | Where-Object { $_.EnUso }).Count -gt 0)
    foreach ($k in $grupos.Keys) {
        $lista = @($grupos[$k])
        $dup = ($lista.Count -gt 1)
        $masNuevo = @($lista | Sort-Object -Property @{ Expression = { $v = [version]'0.0'; [void][version]::TryParse([string]$_.Version, [ref]$v); $v } } -Descending)[0].Publicado
        foreach ($p in $lista) {
            $estado = (T 'Instalado')
            $borrable = $false
            if ($dup -and $p.EnUso) { $estado = (T 'Repetido (en uso)') }
            elseif ($dup -and $hayDatosDeUso -and $p.Publicado -ne $masNuevo) { $estado = (T 'Repetido viejo'); $borrable = $true }
            elseif ($p.EnUso) { $estado = (T 'En uso') }
            [void]$salida.Add([pscustomobject]@{
                Publicado = [string]$p.Publicado
                Original = [string]$p.Original
                Proveedor = [string]$p.Proveedor
                Clase = [string]$p.Clase
                Version = [string]$p.Version
                Fecha = [string]$p.Fecha
                EnUso = [bool]$p.EnUso
                Dispositivo = [string]$p.Dispositivo
                Duplicado = $dup
                Borrable = $borrable
                Estado = $estado
            })
        }
    }
    return @($salida | Sort-Object -Property @{ Expression = { if ($_.Borrable) { 0 } elseif ($_.Duplicado) { 1 } elseif ($_.EnUso) { 2 } else { 3 } } }, @{ Expression = { $_.Clase } }, @{ Expression = { $_.Publicado } })
}

function Mostrar-PaquetesDrivers {
    if ($null -eq $script:gridDrivers) { return }
    $script:gridDrivers.Rows.Clear()
    foreach ($p in $script:PaquetesDrivers) {
        $i = $script:gridDrivers.Rows.Add()
        $r = $script:gridDrivers.Rows[$i]
        $r.Tag = $p
        $r.Cells['Paquete'].Value = [string]$p.Publicado
        $r.Cells['Dispositivo'].Value = [string]$p.Dispositivo
        $r.Cells['Proveedor'].Value = [string]$p.Proveedor
        $r.Cells['Clase'].Value = [string]$p.Clase
        $r.Cells['Version'].Value = [string]$p.Version
        $r.Cells['Fecha'].Value = [string]$p.Fecha
        $r.Cells['Estado'].Value = [string]$p.Estado
        if ($p.Borrable) { $r.DefaultCellStyle.ForeColor = $C_ROJO }
        elseif ($p.EnUso) { $r.DefaultCellStyle.ForeColor = $C_TEXTO }
        else { $r.DefaultCellStyle.ForeColor = $C_TEXTO2 }
    }
}

function Get-DispositivosProblema {
    $lista = New-Object System.Collections.ArrayList
    $textos = @{
        1 = 'Mal configurado'; 3 = 'El controlador está dañado'; 10 = 'No puede iniciar'; 12 = 'Faltan recursos libres';
        14 = 'Necesita reiniciar'; 18 = 'Hay que reinstalar el controlador'; 19 = 'Configuración dañada'; 21 = 'Windows lo está quitando';
        22 = 'Desactivado'; 24 = 'No está presente o no funciona'; 28 = 'Sin controlador instalado'; 29 = 'Desactivado por el equipo';
        31 = 'No funciona bien'; 37 = 'El controlador no pudo cargar'; 39 = 'Controlador dañado o ausente'; 43 = 'Windows lo detuvo por un error'; 52 = 'Controlador sin firma válida'
    }
    try {
        $todos = @(Get-CimInstance -ClassName Win32_PnPEntity -ErrorAction Stop | Where-Object { [int]$_.ConfigManagerErrorCode -ne 0 -and [int]$_.ConfigManagerErrorCode -ne 45 })
        foreach ($d in $todos) {
            $cod = [int]$d.ConfigManagerErrorCode
            $txt = 'Problema (código ' + $cod + ')'
            if ($textos.ContainsKey($cod)) { $txt = $textos[$cod] }
            $id = ''
            try { if ($d.HardwareID) { $id = [string]@($d.HardwareID)[0] } } catch { }
            if ($id -eq '') { $id = [string]$d.PNPDeviceID }
            $nombre = [string]$d.Name
            if ([string]::IsNullOrWhiteSpace($nombre)) { $nombre = 'Dispositivo desconocido' }
            [void]$lista.Add([pscustomobject]@{ Nombre = $nombre; Problema = $txt; Codigo = $cod; Id = $id; Clase = [string]$d.PNPClass })
        }
    } catch { }
    return @($lista)
}

function Respaldar-Drivers {
    param([string]$Destino)
    $r = [pscustomobject]@{ Ok = $false; Carpeta = $Destino; Texto = '' }
    try {
        [void](New-Item -ItemType Directory -Path $Destino -Force -ErrorAction Stop)
        $exe = Join-Path $env:SystemRoot 'System32\pnputil.exe'
        $r.Texto = (& $exe /export-driver * $Destino 2>&1 | Out-String)
        $r.Ok = ($LASTEXITCODE -eq 0)
    } catch { $r.Texto = $_.Exception.Message }
    return $r
}

$script:RespaldoDrivers = ''

function Iniciar-RespaldoDrivers {
    if ($script:Cargando) { return }
    [void](Crear-PuntoRestauracion 'respaldo de controladores')
    $base = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Marea\Respaldo de controladores'
    $destino = Join-Path $base (Get-Date).ToString('yyyy-MM-dd HH.mm')
    $script:Cargando = $true
    $script:lblDrvEstado.Text = 'Guardando una copia de tus controladores... puede tardar unos minutos.'
    $script:lblDrvEstado.ForeColor = $C_TEXTO2
    $codigo = (Get-Definicion @('Respaldar-Drivers')) + "`r`nRespaldar-Drivers -Destino '" + $destino.Replace("'", "''") + "'"
    $fin = {
        param($salida)
        $script:Cargando = $false
        $r = $null
        try { $r = @($salida)[0] } catch { $r = $null }
        if ($null -ne $r -and $r.Ok) {
            $script:RespaldoDrivers = [string]$r.Carpeta
            $script:lblDrvEstado.Text = ('Respaldo listo en Documentos\Marea\Respaldo de controladores. Si algo falla, puede reinstalarlos desde ahí.')
            $script:lblDrvEstado.ForeColor = $C_VERDE
            try { Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + [string]$r.Carpeta + '"') } catch { }
        } else {
            $script:lblDrvEstado.Text = 'No se pudo completar el respaldo. No se borró ni cambió nada.'
            $script:lblDrvEstado.ForeColor = $C_ROJO
        }
    }
    if (-not (Iniciar-Trabajo $codigo $fin)) {
        $script:Cargando = $false
        $script:lblDrvEstado.Text = 'Hay otra tarea en curso. Intente de nuevo en unos segundos.'
    }
}

function Mostrar-Problemas {
    param($Lista)
    if ($null -eq $script:gridProblemas) { return }
    $script:gridProblemas.Rows.Clear()
    foreach ($d in @($Lista)) {
        if ($null -eq $d) { continue }
        $i = $script:gridProblemas.Rows.Add()
        $r = $script:gridProblemas.Rows[$i]
        $r.Tag = $d
        $r.Cells['PDisp'].Value = [string]$d.Nombre
        $r.Cells['PProblema'].Value = [string]$d.Problema
        $r.Cells['PId'].Value = [string]$d.Id
        if ([int]$d.Codigo -eq 28) { $r.Cells['PProblema'].Style.ForeColor = $C_NARANJO }
    }
    $n = $script:gridProblemas.Rows.Count
    if ($n -eq 0) { $script:lblProblemas.Text = 'Todos tus dispositivos tienen su controlador y funcionan bien.'; $script:lblProblemas.ForeColor = $C_VERDE }
    else { $script:lblProblemas.Text = ($n.ToString() + ' dispositivo(s) necesitan atención. Copie el identificador o búsquelo en el catálogo oficial de Microsoft.'); $script:lblProblemas.ForeColor = $C_NARANJO }
}

function Cargar-Drivers {
    if ($script:Cargando) { return }
    $script:Cargando = $true
    if ($null -ne $script:lblDrvEstado) {
        $script:lblDrvEstado.Text = 'Leyendo los drivers instalados...'
        $script:lblDrvEstado.ForeColor = $C_TEXTO2
    }
    $codigo = (Get-Definicion @('Get-DatosDrivers', 'Get-DispositivosProblema')) + "`r`n`$d = Get-DatosDrivers`r`ntry { `$d | Add-Member -NotePropertyName Problemas -NotePropertyValue @(Get-DispositivosProblema) -Force } catch { }`r`n`$d"
    $fin = {
        param($salida)
        $script:Cargando = $false
        $datos = $null
        try { $datos = @($salida)[0] } catch { $datos = $null }
        if ($null -eq $datos) {
            if ($null -ne $script:lblDrvEstado) {
                $script:lblDrvEstado.Text = 'No pude leer los drivers instalados.'
                $script:lblDrvEstado.ForeColor = $C_ROJO
            }
            return
        }
        try { Mostrar-Problemas $datos.Problemas } catch { }
        $script:PaquetesDrivers = @(Armar-Drivers $datos.Paquetes)
        Mostrar-PaquetesDrivers
        $total = $script:PaquetesDrivers.Count
        $repetidos = @($script:PaquetesDrivers | Where-Object { $_.Borrable }).Count
        if (-not [string]::IsNullOrWhiteSpace([string]$datos.Error)) {
            $script:lblDrvEstado.Text = (TF 'No pude leer la tienda de drivers: {0}' ([string]$datos.Error))
            $script:lblDrvEstado.ForeColor = $C_ROJO
        } elseif ($repetidos -gt 0) {
            $script:lblDrvEstado.Text = ($total.ToString() + ' paquetes de driver. ' + $repetidos + ' son copias viejas repetidas (marcadas en rojo).')
            $script:lblDrvEstado.ForeColor = $C_TEXTO
        } else {
            $script:lblDrvEstado.Text = ($total.ToString() + ' paquetes de driver y ninguno repetido.')
            $script:lblDrvEstado.ForeColor = $C_TEXTO2
        }
        $script:Cargada['drivers'] = $true
    }
    $ok = Iniciar-Trabajo $codigo $fin
    if (-not $ok) {
        $script:Cargando = $false
        if ($null -ne $script:lblDrvEstado) { $script:lblDrvEstado.Text = 'Hay otra tarea en curso. Intente de nuevo en unos segundos.' }
    }
}

function Desarmar-Toggle {
    $script:CambiandoToggle = $true
    try {
        if ($null -ne $script:chkEliminar) {
            $script:chkEliminar.Checked = $false
            $script:chkEliminar.Text = 'Eliminar drivers repetidos: APAGADO'
            $script:chkEliminar.FlatAppearance.BorderColor = $C_LINEA
            $script:chkEliminar.ForeColor = $C_TEXTO
            $script:chkEliminar.BackColor = $C_CAMPO
        }
    } catch { }
    $script:CambiandoToggle = $false
}

function Eliminar-Repetidos {
    $borrables = @($script:PaquetesDrivers | Where-Object { $_.Borrable })
    if ($borrables.Count -eq 0) {
        $script:lblDrvEstado.Text = 'No hay copias viejas repetidas para borrar.'
        $script:lblDrvEstado.ForeColor = $C_TEXTO2
        Desarmar-Toggle
        return
    }
    $lista = ''
    $n = 0
    foreach ($b in $borrables) {
        $n = $n + 1
        if ($n -le 12) {
            $linea = '  ' + $b.Publicado
            if ($b.Clase -ne '') { $linea = $linea + '  (' + $b.Clase + ')' }
            if ($b.Version -ne '') { $linea = $linea + '  v' + $b.Version }
            $lista = $lista + $linea + [char]13 + [char]10
        }
    }
    if ($n -gt 12) { $lista = $lista + '  ... y ' + ($n - 12) + ' mas.' + [char]13 + [char]10 }
    $texto = 'Se van a borrar ' + $n + ' paquetes de driver VIEJOS (copias repetidas):' + [char]13 + [char]10 + [char]13 + [char]10 + $lista + [char]13 + [char]10 + 'Ninguno esta en uso por un dispositivo, asi que no deberia dejar nada sin funcionar. Aun asi, si algo sale mal se puede volver con un punto de restauracion de Windows.' + [char]13 + [char]10 + [char]13 + [char]10 + '¿Desea continuar?'
    $resp = [System.Windows.Forms.MessageBox]::Show($texto, 'Marea - borrar drivers repetidos', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
    if ($resp -ne [System.Windows.Forms.DialogResult]::Yes) {
        Desarmar-Toggle
        $script:lblDrvEstado.Text = 'Cancelado: no se borró nada.'
        $script:lblDrvEstado.ForeColor = $C_TEXTO2
        return
    }
    if (-not (Confirmar-PuntoRestauracion 'antes de borrar copias de controladores' $script:lblDrvEstado)) { Desarmar-Toggle; return }
    $inf = ''
    foreach ($b in $borrables) { $inf = $inf + "'" + $b.Publicado + "'," }
    $inf = $inf.TrimEnd(',')
    $script:Cargando = $true
    $script:chkEliminar.Enabled = $false
    $script:lblDrvEstado.Text = ('Borrando ' + $n + ' paquete(s)...')
    $script:lblDrvEstado.ForeColor = $C_TEXTO2
    $codigo = (Get-Definicion @('Borrar-Paquetes')) + "`r`nBorrar-Paquetes -Infs @(" + $inf + ")"
    $fin = {
        param($salida)
        $script:Cargando = $false
        if ($null -ne $script:chkEliminar) { $script:chkEliminar.Enabled = $true }
        Desarmar-Toggle
        $datos = $null
        try { $datos = @($salida)[0] } catch { $datos = $null }
        if ($null -eq $datos) {
            $script:lblDrvEstado.Text = 'No pude completar el borrado.'
            $script:lblDrvEstado.ForeColor = $C_ROJO
            return
        }
        $ok = 0
        $mal = 0
        $motivo = ''
        foreach ($r in $datos.Resultados) {
            if ($r.Ok) { $ok = $ok + 1 }
            else {
                $mal = $mal + 1
                if ($motivo -eq '') { $motivo = Get-TextoPnputil ([int]$r.Codigo) ([string]$r.Texto) }
            }
        }
        $txt = (TF 'Listo: {0} paquete(s) borrados' $ok)
        if ($mal -gt 0) {
            $txt = $txt + ', ' + $mal + ' no se pudieron borrar'
            if ($motivo -ne '') { $txt = $txt + ' (' + $motivo + ')' }
        }
        $script:lblDrvEstado.Text = $txt + '.'
        if ($mal -gt 0) { $script:lblDrvEstado.ForeColor = $C_ROJO } else { $script:lblDrvEstado.ForeColor = $C_TEXTO }
        $script:Cargada['drivers'] = $false
        Cargar-Drivers
    }
    $ok = Iniciar-Trabajo $codigo $fin
    if (-not $ok) {
        $script:Cargando = $false
        if ($null -ne $script:chkEliminar) { $script:chkEliminar.Enabled = $true }
        Desarmar-Toggle
        $script:lblDrvEstado.Text = 'Hay otra tarea en curso. Intente de nuevo en unos segundos.'
    }
}

# ---------------------------------------------------------------------
#  Punto de restauracion: se crea antes de desinstalar o tocar drivers.
#  Corre aparte para que la ventana no se congele.
# ---------------------------------------------------------------------
function Crear-PuntoRestauracion {
    param([string]$Motivo)
    $ps = $null
    try {
        $ps = [powershell]::Create()
        [void]$ps.AddScript({
            param($d)
            try { Checkpoint-Computer -Description $d -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop -WarningAction SilentlyContinue; 'ok' }
            catch { [string]$_.Exception.Message }
        }).AddArgument(('Marea: ' + $Motivo))
        $h = $ps.BeginInvoke()
        $vueltas = 0
        while (-not $h.IsCompleted -and $vueltas -lt 3000) {
            [System.Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 100
            $vueltas = $vueltas + 1
        }
        if (-not $h.IsCompleted) { return 'Windows tardó demasiado en responder.' }
        $r = @($ps.EndInvoke($h))
        if ($r.Count -gt 0) { return [string]$r[-1] }
        return 'ok'
    } catch {
        return [string]$_.Exception.Message
    } finally {
        try { if ($null -ne $ps) { $ps.Dispose() } } catch { }
    }
}

# Devuelve $true si se puede seguir. Si falla, pregunta.
function Confirmar-PuntoRestauracion {
    param([string]$Motivo, $Etiqueta)
    try { if ($null -ne $Etiqueta) { $Etiqueta.Text = 'Creando un punto de restauración por seguridad...'; $Etiqueta.ForeColor = $C_TEXTO2 } } catch { }
    $r = Crear-PuntoRestauracion $Motivo
    if ($r -eq 'ok') {
        try { if ($null -ne $Etiqueta) { $Etiqueta.Text = 'Punto de restauración creado.' } } catch { }
        return $true
    }
    $texto = 'No pude crear un punto de restauración.' + [char]13 + [char]10 + [char]13 + [char]10 +
        'Suele pasar cuando la Restauración del sistema está desactivada (común en Windows modificados).' + [char]13 + [char]10 + [char]13 + [char]10 +
        '¿Desea continuar de todas formas, sin esa copia de seguridad?'
    $resp = [System.Windows.Forms.MessageBox]::Show($texto, 'Marea', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
    if ($resp -eq [System.Windows.Forms.DialogResult]::Yes) { return $true }
    try { if ($null -ne $Etiqueta) { $Etiqueta.Text = 'Cancelado: no se cambió nada.' } } catch { }
    return $false
}

# ---------------------------------------------------------------------
#  Reparar: soluciones de un clic. Corren en segundo plano.
# ---------------------------------------------------------------------
function Invoke-Reparacion {
    param([string]$Tipo)
    $l = New-Object System.Collections.ArrayList
    $ok = $true
    $pnp = Join-Path $env:SystemRoot 'System32\pnputil.exe'
    $escanear = { try { [void](& $pnp /scan-devices 2>&1) } catch { } }
    try {
        if ($Tipo -eq 'sonido') {
            try { Restart-Service -Name 'AudioEndpointBuilder' -Force -ErrorAction Stop; [void]$l.Add('Se reiniciaron los servicios de sonido de Windows.') }
            catch { try { Restart-Service -Name 'Audiosrv' -Force -ErrorAction Stop; [void]$l.Add('Se reinició el servicio de sonido de Windows.') } catch { $ok = $false; [void]$l.Add('No se pudo reiniciar el servicio de sonido.') } }
            & $escanear
            [void]$l.Add('Se buscaron dispositivos de sonido nuevos o desconectados.')
            $malos = @(Get-DispositivosProblema | Where-Object { $_.Clase -match 'AudioEndpoint|MEDIA' })
            if ($malos.Count -gt 0) {
                $ok = $false
                foreach ($m in $malos) { [void]$l.Add('Sigue con problemas: ' + $m.Nombre + ' (' + $m.Problema + '). Revíselo en Controladores.') }
            } else {
                [void]$l.Add('Los dispositivos de sonido no muestran errores. Si aún no escucha, revise el volumen y la salida elegida en la configuración de sonido.')
            }
        } elseif ($Tipo -eq 'internet') {
            try { [void](& ipconfig.exe /flushdns 2>&1); [void]$l.Add('Se limpió la memoria de direcciones (DNS).') } catch { }
            try { [void](& ipconfig.exe /renew 2>&1); [void]$l.Add('Se pidió una conexión nueva al router.') } catch { }
            $ad = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue)
            $arriba = @($ad | Where-Object { [string]$_.Status -eq 'Up' })
            if ($ad.Count -eq 0) { $ok = $false; [void]$l.Add('No encontré adaptadores de red. Puede faltar su controlador: revise la sección Controladores.') }
            elseif ($arriba.Count -eq 0) { $ok = $false; [void]$l.Add('Ningún adaptador está conectado. Revise que el wifi esté encendido o el cable bien puesto.') }
            else { foreach ($a in $arriba) { [void]$l.Add('Conectado por: ' + [string]$a.Name + ' (' + [string]$a.InterfaceDescription + ').') } }
            $hay = $false
            try { $w = Invoke-WebRequest -Uri 'http://www.msftconnecttest.com/connecttest.txt' -UseBasicParsing -TimeoutSec 8 -ErrorAction Stop; $hay = ([string]$w.Content -like 'Microsoft Connect Test*') } catch { $hay = $false }
            if ($hay) { [void]$l.Add('Hay internet: la prueba con Microsoft respondió bien.') }
            else { $ok = $false; [void]$l.Add('Todavía no hay internet. Pruebe "Restablecer la red" o reinicie el router.') }
        } elseif ($Tipo -eq 'red') {
            [void](& netsh.exe winsock reset 2>&1)
            [void](& netsh.exe int ip reset 2>&1)
            [void]$l.Add('Se restableció la configuración de red de Windows.')
            [void]$l.Add('Reinicie el equipo para terminar. Las redes wifi guardadas no se borran.')
        } elseif ($Tipo -eq 'pantalla') {
            & $escanear
            $vc = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue)
            if ($vc.Count -eq 0) { $ok = $false; [void]$l.Add('No pude leer la tarjeta de video.') }
            foreach ($v in $vc) {
                $nom = [string]$v.Name
                if ($nom -match '(?i)basic display|b.sico de pantalla|basic render') {
                    $ok = $false
                    [void]$l.Add('La tarjeta de video usa el controlador básico de Windows: por eso la imagen o la resolución se ven mal.')
                    [void]$l.Add('Descargue el controlador oficial con los botones NVIDIA, AMD o Intel de la sección Actualizaciones.')
                } else {
                    $t = 'Tarjeta de video: ' + $nom + ' (controlador ' + [string]$v.DriverVersion + ')'
                    if ($v.CurrentHorizontalResolution) { $t = $t + ', resolución ' + $v.CurrentHorizontalResolution + ' x ' + $v.CurrentVerticalResolution }
                    [void]$l.Add($t + '.')
                }
            }
            if ($ok) { [void]$l.Add('El controlador de video está bien. Si algo se ve borroso, elija la resolución "recomendada" en Configuración de pantalla.') }
        } elseif ($Tipo -eq 'dispositivos') {
            & $escanear
            [void]$l.Add('Windows volvió a buscar todos los dispositivos conectados.')
            $malos = @(Get-DispositivosProblema)
            if ($malos.Count -eq 0) { [void]$l.Add('Todos los dispositivos funcionan bien.') }
            else {
                $ok = $false
                foreach ($m in $malos) { [void]$l.Add('Necesita atención: ' + $m.Nombre + ' (' + $m.Problema + ').') }
                [void]$l.Add('En Controladores puede copiar su identificador o buscarlo en el catálogo de Microsoft.')
            }
        } elseif ($Tipo -eq 'revision') {
            $malos = @(Get-DispositivosProblema)
            if ($malos.Count -eq 0) { [void]$l.Add('Dispositivos: todos funcionan bien.') }
            else { $ok = $false; [void]$l.Add('Dispositivos: ' + $malos.Count + ' necesitan atención (vea Controladores).') }
            try {
                $c = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction Stop
                $pct = [Math]::Round(100 * [double]$c.FreeSpace / [double]$c.Size)
                $gb = [Math]::Round([double]$c.FreeSpace / 1GB, 1)
                if ($pct -lt 10) { $ok = $false; [void]$l.Add('Disco C: quedan ' + $gb + ' GB libres (' + $pct + '%). Conviene liberar espacio en Limpieza.') }
                else { [void]$l.Add('Disco C: ' + $gb + ' GB libres (' + $pct + '%).') }
            } catch { }
            try {
                $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
                $usada = [Math]::Round(100 - (100 * [double]$os.FreePhysicalMemory / [double]$os.TotalVisibleMemorySize))
                [void]$l.Add('Memoria en uso: ' + $usada + '%.')
                $dias = ((Get-Date) - $os.LastBootUpTime).Days
                if ($dias -ge 7) { [void]$l.Add('El equipo lleva ' + $dias + ' días sin reiniciarse. Un reinicio suele ayudar.') }
                foreach ($v in @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue)) {
                    if ([string]$v.Name -match '(?i)basic display|basic render') { $ok = $false; [void]$l.Add('Video: falta el controlador de la tarjeta de video (use Reparar > La pantalla se ve mal).') }
                }
            } catch { }
            try {
                $svc = Get-Service -Name 'wuauserv' -ErrorAction Stop
                if ([string]$svc.StartType -eq 'Disabled') { [void]$l.Add('Windows Update: desactivado. Marea puede ayudar igual desde Controladores.') }
                else { [void]$l.Add('Windows Update: disponible.') }
            } catch { [void]$l.Add('Windows Update: no viene en este Windows. Marea puede ayudar igual desde Controladores.') }
            $rp = $true
            try { [void](Get-ComputerRestorePoint -ErrorAction Stop) } catch { $rp = $false }
            if ($rp) { [void]$l.Add('Restauración del sistema: activa. Marea crea un punto antes de cada cambio importante.') }
            else { [void]$l.Add('Restauración del sistema: parece desactivada. Marea avisará antes de cambios importantes.') }
        }
    } catch {
        $ok = $false
        [void]$l.Add('Algo salió mal: ' + $_.Exception.Message)
    }
    return [pscustomobject]@{ Ok = $ok; Lineas = @($l) }
}

function Iniciar-Reparacion {
    param([string]$Tipo, [string]$Titulo)
    if ($script:Cargando) {
        $script:lblRepResultado.Text = 'Hay otra tarea en curso. Intente de nuevo en unos segundos.'
        return
    }
    if ($Tipo -eq 'red') {
        $r = [System.Windows.Forms.MessageBox]::Show('Esto restablece la configuración de red de Windows y hay que reiniciar el equipo después. No borra las redes wifi guardadas.' + [char]13 + [char]10 + [char]13 + [char]10 + '¿Continuar?', 'Restablecer la red', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
        if ($r -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    }
    $script:Cargando = $true
    $script:lblRepTitulo.Text = $Titulo
    $script:lblRepResultado.Text = 'Trabajando... esto puede tardar unos segundos.'
    $script:lblRepResultado.ForeColor = $C_TEXTO2
    $codigo = (Get-Definicion @('Invoke-Reparacion', 'Get-DispositivosProblema')) + "`r`nInvoke-Reparacion -Tipo '" + $Tipo + "'"
    $fin = {
        param($salida)
        $script:Cargando = $false
        $r = $null
        try { $r = @($salida)[-1] } catch { $r = $null }
        if ($null -eq $r) {
            $script:lblRepResultado.Text = 'No se pudo completar. No se cambió nada más.'
            $script:lblRepResultado.ForeColor = $C_ROJO
            return
        }
        $txt = ''
        foreach ($x in @($r.Lineas)) { $txt = $txt + [char]0x2022 + '  ' + [string]$x + [char]13 + [char]10 }
        $script:lblRepResultado.Text = $txt
        if ($r.Ok) { $script:lblRepResultado.ForeColor = $C_VERDE2 } else { $script:lblRepResultado.ForeColor = $C_NARANJO }
        Play-Sonido
    }
    if (-not (Iniciar-Trabajo $codigo $fin)) {
        $script:Cargando = $false
        $script:lblRepResultado.Text = 'Hay otra tarea en curso. Intente de nuevo en unos segundos.'
    }
}

function New-VistaReparar {
    $v = New-Vista 'reparar'
    $t = New-Object System.Windows.Forms.TableLayoutPanel
    $t.Dock = [System.Windows.Forms.DockStyle]::Fill
    $t.ColumnCount = 1
    $t.RowCount = 3
    $t.BackColor = $C_FONDO
    Add-Columna $t 'pct' 100
    Add-Fila $t 'abs' 108
    Add-Fila $t 'pct' 100
    Add-Fila $t 'abs' 190

    $enc = New-Encabezado 'Reparar' 'Soluciones de un clic para los problemas más comunes. Ninguna borra archivos ni programas.'
    [void]$t.Controls.Add($enc, 0, 0)

    $flujo = New-Object System.Windows.Forms.FlowLayoutPanel
    $flujo.Dock = [System.Windows.Forms.DockStyle]::Fill
    $flujo.AutoScroll = $true
    $flujo.BackColor = $C_FONDO
    $flujo.Padding = New-Object System.Windows.Forms.Padding(26, 14, 10, 4)
    $tarjetas = @(
        @{ Tipo = 'revision';     Icono = 0xE9D9; Titulo = 'Revisión completa';      Texto = 'Revisa dispositivos, disco, memoria, video y Windows Update, y le dice qué conviene hacer.'; Boton = 'Revisar' },
        @{ Tipo = 'sonido';       Icono = 0xE767; Titulo = 'No tengo sonido';        Texto = 'Reinicia el sonido de Windows y busca dispositivos de audio con fallas.'; Boton = 'Reparar' },
        @{ Tipo = 'internet';     Icono = 0xE701; Titulo = 'No tengo internet';      Texto = 'Limpia la memoria de direcciones, renueva la conexión y prueba si hay internet.'; Boton = 'Reparar' },
        @{ Tipo = 'pantalla';     Icono = 0xE7F4; Titulo = 'La pantalla se ve mal';  Texto = 'Comprueba si la tarjeta de video tiene su controlador y qué resolución usa.'; Boton = 'Revisar' },
        @{ Tipo = 'dispositivos'; Icono = 0xE772; Titulo = 'Algo no funciona';       Texto = 'Hace que Windows vuelva a buscar el mouse, teclado, USB y demás dispositivos.'; Boton = 'Buscar' },
        @{ Tipo = 'red';          Icono = 0xE968; Titulo = 'Restablecer la red';     Texto = 'Solución más profunda para internet. Hay que reiniciar el equipo después.'; Boton = 'Restablecer' }
    )
    foreach ($d in $tarjetas) {
        $c = New-Object System.Windows.Forms.Panel
        $c.Size = New-Object System.Drawing.Size(300, 168)
        $c.Margin = New-Object System.Windows.Forms.Padding(8)
        $c.BackColor = $C_PANEL
        $c.add_Paint({
            param($o, $e)
            try { $l = New-Object System.Drawing.Pen($C_LINEA, 1); $e.Graphics.DrawRectangle($l, 0, 0, ($o.Width - 1), ($o.Height - 1)); $l.Dispose() } catch { }
        })
        $ic = New-Object System.Windows.Forms.Label
        $ic.Text = [string][char]$d.Icono
        $ic.Font = New-Object System.Drawing.Font($C_FUENTE_ICONO, 18)
        $ic.ForeColor = $C_ACENTO
        $ic.BackColor = $C_PANEL
        $ic.AutoSize = $false
        $ic.Size = New-Object System.Drawing.Size(40, 36)
        $ic.Location = New-Object System.Drawing.Point(16, 16)
        $ti = New-Object System.Windows.Forms.Label
        $ti.Text = $d.Titulo
        $ti.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 12)
        $ti.ForeColor = $C_TEXTO
        $ti.BackColor = $C_PANEL
        $ti.AutoSize = $false
        $ti.Size = New-Object System.Drawing.Size(230, 28)
        $ti.Location = New-Object System.Drawing.Point(58, 20)
        $tx = New-Object System.Windows.Forms.Label
        $tx.Text = $d.Texto
        $tx.Font = New-Object System.Drawing.Font('Segoe UI', 9)
        $tx.ForeColor = $C_TEXTO2
        $tx.BackColor = $C_PANEL
        $tx.AutoSize = $false
        $tx.Size = New-Object System.Drawing.Size(270, 54)
        $tx.Location = New-Object System.Drawing.Point(16, 60)
        $b = New-Boton $d.Boton 130
        $b.Location = New-Object System.Drawing.Point(16, 120)
        $b.Size = New-Object System.Drawing.Size(130, 32)
        if ($d.Tipo -eq 'revision') { Set-BotonAcento $b 9.5 }
        $b.Tag = @($d.Tipo, $d.Titulo)
        $b.add_Click({ param($o) Iniciar-Reparacion ([string]$o.Tag[0]) ([string]$o.Tag[1]) })
        $c.Controls.Add($ic)
        $c.Controls.Add($ti)
        $c.Controls.Add($tx)
        $c.Controls.Add($b)
        $flujo.Controls.Add($c)
    }
    [void]$t.Controls.Add($flujo, 0, 1)

    $res = New-Object System.Windows.Forms.Panel
    $res.Dock = [System.Windows.Forms.DockStyle]::Fill
    $res.BackColor = $C_FONDO1
    $res.Padding = New-Object System.Windows.Forms.Padding(34, 10, 34, 10)
    $script:lblRepResultado = New-Object System.Windows.Forms.Label
    $script:lblRepResultado.Text = 'Elija una opción. Aquí verá qué se hizo y qué encontró Marea.'
    $script:lblRepResultado.Font = New-Object System.Drawing.Font('Segoe UI', 10)
    $script:lblRepResultado.ForeColor = $C_TEXTO2
    $script:lblRepResultado.Dock = [System.Windows.Forms.DockStyle]::Fill
    $script:lblRepTitulo = New-Object System.Windows.Forms.Label
    $script:lblRepTitulo.Text = 'Resultado'
    $script:lblRepTitulo.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 11)
    $script:lblRepTitulo.ForeColor = $C_TEXTO
    $script:lblRepTitulo.Dock = [System.Windows.Forms.DockStyle]::Top
    $script:lblRepTitulo.Height = 28
    $res.Controls.Add($script:lblRepResultado)
    $res.Controls.Add($script:lblRepTitulo)
    [void]$t.Controls.Add($res, 0, 2)

    $v.Controls.Add($t)
    return $v
}

# ---------------------------------------------------------------------
#  Aligerar Windows: quita apps que vienen de fabrica y desactiva lo que
#  corre de fondo sin aportar. Nada viene marcado; todo queda anotado
#  para poder deshacerlo (las apps se reinstalan desde Microsoft Store).
# ---------------------------------------------------------------------
function Get-CatalogoAligerar {
    return @(
        @{ Id = 'widgets';  Tipo = 'app'; Nombre = 'Widgets (noticias de la barra)'; Patron = 'MicrosoftWindows.Client.WebExperience'; Texto = 'Panel de noticias y clima. Mantiene procesos abiertos todo el tiempo. Es de lo que más memoria libera.' },
        @{ Id = 'phonelink'; Tipo = 'app'; Nombre = 'Vincular móvil'; Patron = 'Microsoft.YourPhone'; Texto = 'Conecta el celular con el PC. Corre de fondo. Quítelo solo si no lo usa.' },
        @{ Id = 'teams';    Tipo = 'app'; Nombre = 'Teams personal'; Patron = 'MicrosoftTeams|MSTeams'; Texto = 'Chat de Microsoft que se abre solo al encender. Si lo usa para clases o trabajo, no lo quite.' },
        @{ Id = 'news';     Tipo = 'app'; Nombre = 'Noticias de Microsoft'; Patron = 'Microsoft.BingNews'; Texto = 'App de noticias que viene instalada.' },
        @{ Id = 'weather';  Tipo = 'app'; Nombre = 'El Tiempo'; Patron = 'Microsoft.BingWeather'; Texto = 'App del clima que viene instalada.' },
        @{ Id = 'tips';     Tipo = 'app'; Nombre = 'Sugerencias y Obtener ayuda'; Patron = 'Microsoft.Getstarted|Microsoft.GetHelp'; Texto = 'Consejos de Windows y asistente de ayuda.' },
        @{ Id = 'feedback'; Tipo = 'app'; Nombre = 'Centro de opiniones'; Patron = 'Microsoft.WindowsFeedbackHub'; Texto = 'Envía comentarios a Microsoft.' },
        @{ Id = 'solitaire'; Tipo = 'app'; Nombre = 'Solitario y juegos con anuncios'; Patron = 'Microsoft.MicrosoftSolitaireCollection|king.com|CandyCrush'; Texto = 'Juegos casuales que vienen instalados, con publicidad.' },
        @{ Id = 'clipchamp'; Tipo = 'app'; Nombre = 'Clipchamp'; Patron = 'Clipchamp'; Texto = 'Editor de video de Microsoft que viene instalado.' },
        @{ Id = 'office';   Tipo = 'app'; Nombre = 'Microsoft 365 (acceso directo)'; Patron = 'Microsoft.MicrosoftOfficeHub'; Texto = 'Solo un acceso a la web de Office. No borra Word ni Excel si los tiene instalados.' },
        @{ Id = 'maps';     Tipo = 'app'; Nombre = 'Mapas y Contactos'; Patron = 'Microsoft.WindowsMaps|Microsoft.People'; Texto = 'Apps de mapas y contactos que vienen instaladas.' },
        @{ Id = 'promo';    Tipo = 'app'; Nombre = 'Apps de promoción'; Patron = 'SpotifyAB|Disney|TikTok|Facebook|Instagram|AmazonVideo|PrimeVideo'; Texto = 'Accesos de Spotify, Disney+, TikTok y otras que Windows instala solo. Si las usa, no las quite.' },
        @{ Id = 'anuncios'; Tipo = 'ajuste'; Nombre = 'Anuncios y apps que se instalan solas'; Texto = 'Evita que Windows muestre sugerencias e instale apps de promoción por su cuenta.' },
        @{ Id = 'fondo';    Tipo = 'ajuste'; Nombre = 'Apps de la Tienda en segundo plano'; Texto = 'Impide que las apps de la Tienda sigan corriendo al cerrarlas. El efecto depende de la versión de Windows.' },
        @{ Id = 'DiagTrack'; Tipo = 'servicio'; Nombre = 'Telemetría de Windows'; Texto = 'Envía datos de uso a Microsoft de fondo. Desactivarlo no afecta a nada que usted use.' },
        @{ Id = 'MapsBroker'; Tipo = 'servicio'; Nombre = 'Administrador de mapas sin conexión'; Texto = 'Actualiza mapas descargados. Innecesario si no usa la app Mapas.' }
    )
}

$script:ClavesAnuncios = @('SilentInstalledAppsEnabled', 'SystemPaneSuggestionsEnabled', 'SoftLandingEnabled', 'SubscribedContent-338388Enabled', 'SubscribedContent-338389Enabled', 'SubscribedContent-353694Enabled', 'SubscribedContent-353696Enabled')

function Get-ItemsAligerar {
    $salida = New-Object System.Collections.ArrayList
    $paquetes = @()
    try { $paquetes = @(Get-AppxPackage -ErrorAction Stop | Where-Object { -not $_.NonRemovable }) } catch { $paquetes = @() }
    $cdm = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    foreach ($c in (Get-CatalogoAligerar)) {
        $estado = ''
        $aplica = $false
        $lista = @()
        if ($c.Tipo -eq 'app') {
            $lista = @($paquetes | Where-Object { $_.Name -match $c.Patron } | ForEach-Object { [string]$_.PackageFullName })
            if ($lista.Count -gt 0) { $estado = 'Instalada'; $aplica = $true } else { $estado = 'No está' }
        } elseif ($c.Id -eq 'anuncios') {
            $activo = $true
            try { $v = Get-ItemProperty -Path $cdm -Name 'SilentInstalledAppsEnabled' -ErrorAction Stop; $activo = ([int]$v.SilentInstalledAppsEnabled -ne 0) } catch { $activo = $true }
            if ($activo) { $estado = 'Activo'; $aplica = $true } else { $estado = 'Ya desactivado' }
        } elseif ($c.Id -eq 'fondo') {
            $activo = $true
            try { $v = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name 'GlobalUserDisabled' -ErrorAction Stop; $activo = ([int]$v.GlobalUserDisabled -ne 1) } catch { $activo = $true }
            if ($activo) { $estado = 'Activo'; $aplica = $true } else { $estado = 'Ya desactivado' }
        } elseif ($c.Tipo -eq 'servicio') {
            try {
                $svc = Get-Service -Name $c.Id -ErrorAction Stop
                if ([string]$svc.StartType -eq 'Disabled') { $estado = 'Ya desactivado' } else { $estado = 'Activo'; $aplica = $true }
            } catch { $estado = 'No está' }
        }
        [void]$salida.Add([pscustomobject]@{ Id = $c.Id; Tipo = $c.Tipo; Nombre = $c.Nombre; Texto = $c.Texto; Estado = $estado; Aplica = $aplica; Paquetes = $lista })
    }
    return @($salida)
}

function Set-Aligerar {
    param([string[]]$Ids, [string]$Registro)
    $res = New-Object System.Collections.ArrayList
    $items = @(Get-ItemsAligerar | Where-Object { $Ids -contains $_.Id -and $_.Aplica })
    $cdm = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    foreach ($it in $items) {
        $ok = $true
        $nota = ''
        try {
            if ($it.Tipo -eq 'app') {
                foreach ($pk in $it.Paquetes) {
                    try { Remove-AppxPackage -Package $pk -ErrorAction Stop; Add-Content -LiteralPath $Registro -Value ('app|' + $it.Nombre) -Encoding UTF8 }
                    catch { $ok = $false; $nota = $_.Exception.Message }
                }
            } elseif ($it.Id -eq 'anuncios') {
                if (-not (Test-Path $cdm)) { [void](New-Item -Path $cdm -Force) }
                foreach ($k in $script:ClavesAnuncios) {
                    $antes = ''
                    try { $antes = [string](Get-ItemProperty -Path $cdm -Name $k -ErrorAction Stop).$k } catch { $antes = '' }
                    Add-Content -LiteralPath $Registro -Value ('reg|' + $cdm + '|' + $k + '|' + $antes) -Encoding UTF8
                    Set-ItemProperty -Path $cdm -Name $k -Value 0 -Type DWord -ErrorAction Stop
                }
            } elseif ($it.Id -eq 'fondo') {
                $ruta = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications'
                if (-not (Test-Path $ruta)) { [void](New-Item -Path $ruta -Force) }
                $antes = ''
                try { $antes = [string](Get-ItemProperty -Path $ruta -Name 'GlobalUserDisabled' -ErrorAction Stop).GlobalUserDisabled } catch { $antes = '' }
                Add-Content -LiteralPath $Registro -Value ('reg|' + $ruta + '|GlobalUserDisabled|' + $antes) -Encoding UTF8
                Set-ItemProperty -Path $ruta -Name 'GlobalUserDisabled' -Value 1 -Type DWord -ErrorAction Stop
            } elseif ($it.Tipo -eq 'servicio') {
                $clave = 'HKLM:\SYSTEM\CurrentControlSet\Services\' + $it.Id
                $inicio = [string](Get-ItemProperty -Path $clave -Name 'Start' -ErrorAction Stop).Start
                $tarde = ''
                try { $tarde = [string](Get-ItemProperty -Path $clave -Name 'DelayedAutostart' -ErrorAction Stop).DelayedAutostart } catch { $tarde = '' }
                Add-Content -LiteralPath $Registro -Value ('svc|' + $it.Id + '|' + $inicio + '|' + $tarde) -Encoding UTF8
                Stop-Service -Name $it.Id -Force -ErrorAction SilentlyContinue
                Set-Service -Name $it.Id -StartupType Disabled -ErrorAction Stop
            }
        } catch { $ok = $false; $nota = $_.Exception.Message }
        [void]$res.Add([pscustomobject]@{ Nombre = $it.Nombre; Ok = $ok; Nota = $nota })
    }
    return @($res)
}

function Deshacer-Aligerar {
    param([string]$Registro)
    $apps = New-Object System.Collections.ArrayList
    $hechos = 0
    if (-not (Test-Path -LiteralPath $Registro)) { return [pscustomobject]@{ Hechos = 0; Apps = @() } }
    $lineas = @(Get-Content -LiteralPath $Registro -Encoding UTF8)
    [array]::Reverse($lineas)
    foreach ($l in $lineas) {
        $p = $l.Split('|')
        try {
            if ($p[0] -eq 'reg') {
                if ($p[3] -eq '') { Remove-ItemProperty -Path $p[1] -Name $p[2] -ErrorAction SilentlyContinue }
                else { Set-ItemProperty -Path $p[1] -Name $p[2] -Value ([int]$p[3]) -Type DWord -ErrorAction Stop }
                $hechos = $hechos + 1
            } elseif ($p[0] -eq 'svc') {
                $clave = 'HKLM:\SYSTEM\CurrentControlSet\Services\' + $p[1]
                Set-ItemProperty -Path $clave -Name 'Start' -Value ([int]$p[2]) -Type DWord -ErrorAction Stop
                if ($p[3] -ne '') { Set-ItemProperty -Path $clave -Name 'DelayedAutostart' -Value ([int]$p[3]) -Type DWord -ErrorAction SilentlyContinue }
                if ([int]$p[2] -eq 2) { Start-Service -Name $p[1] -ErrorAction SilentlyContinue }
                $hechos = $hechos + 1
            } elseif ($p[0] -eq 'app') {
                if (-not $apps.Contains($p[1])) { [void]$apps.Add($p[1]) }
            }
        } catch { }
    }
    Remove-Item -LiteralPath $Registro -Force -ErrorAction SilentlyContinue
    return [pscustomobject]@{ Hechos = $hechos; Apps = @($apps) }
}

function Get-RegistroAligerar {
    try { if (-not (Test-Path -LiteralPath $script:RutaDatos)) { [void](New-Item -ItemType Directory -Path $script:RutaDatos -Force) } } catch { }
    return (Join-Path $script:RutaDatos 'aligerar.txt')
}

function Mostrar-Aligerar {
    param($Lista)
    $script:gridAligerar.Rows.Clear()
    foreach ($x in @($Lista)) {
        if ($null -eq $x) { continue }
        $i = $script:gridAligerar.Rows.Add()
        $r = $script:gridAligerar.Rows[$i]
        $r.Tag = $x
        $r.Cells['AMarcar'].Value = $false
        $r.Cells['ANombre'].Value = [string]$x.Nombre
        $r.Cells['ATexto'].Value = [string]$x.Texto
        $r.Cells['AEstado'].Value = [string]$x.Estado
        if (-not $x.Aplica) {
            $r.Cells['AMarcar'].ReadOnly = $true
            $r.DefaultCellStyle.ForeColor = $C_TEXTO3
        } else {
            $r.Cells['AEstado'].Style.ForeColor = $C_NARANJO
        }
    }
    $n = @($Lista | Where-Object { $_.Aplica }).Count
    if ($n -eq 0) { $script:lblAliEstado.Text = 'Su Windows ya está liviano: no hay nada de esta lista para quitar.'; $script:lblAliEstado.ForeColor = $C_VERDE }
    else { $script:lblAliEstado.Text = ($n.ToString() + ' elementos se pueden quitar o desactivar. Marque los que no use y pulse Aligerar.'); $script:lblAliEstado.ForeColor = $C_TEXTO }
}

function Cargar-Aligerar {
    if ($script:Cargando) { return }
    $script:Cargando = $true
    $script:lblAliEstado.Text = 'Revisando qué trae su Windows...'
    $script:lblAliEstado.ForeColor = $C_TEXTO2
    $codigo = (Get-Definicion @('Get-CatalogoAligerar', 'Get-ItemsAligerar')) + "`r`nGet-ItemsAligerar"
    $fin = {
        param($salida)
        $script:Cargando = $false
        Mostrar-Aligerar @($salida)
        $script:Cargada['aligerar'] = $true
    }
    if (-not (Iniciar-Trabajo $codigo $fin)) {
        $script:Cargando = $false
        $script:lblAliEstado.Text = 'Hay otra tarea en curso. Intente de nuevo en unos segundos.'
    }
}

function Aplicar-Aligerar {
    if ($script:Cargando) { return }
    $ids = @()
    $nombres = ''
    foreach ($r in $script:gridAligerar.Rows) {
        $x = $r.Tag
        if ($null -eq $x -or -not $x.Aplica) { continue }
        $m = $false
        try { $m = [bool]$r.Cells['AMarcar'].Value } catch { $m = $false }
        if ($m) { $ids += [string]$x.Id; $nombres = $nombres + '  ' + [char]0x2022 + ' ' + $x.Nombre + [char]13 + [char]10 }
    }
    if ($ids.Count -eq 0) {
        [void][System.Windows.Forms.MessageBox]::Show('No hay nada marcado. Marque lo que no use y pulse Aligerar.', 'Aligerar Windows')
        return
    }
    $txt = 'Se va a quitar o desactivar:' + [char]13 + [char]10 + [char]13 + [char]10 + $nombres + [char]13 + [char]10 +
        'Los ajustes se pueden deshacer con el botón Deshacer. Las apps quitadas se pueden volver a instalar gratis desde Microsoft Store.' + [char]13 + [char]10 + [char]13 + [char]10 + '¿Continuar?'
    $resp = [System.Windows.Forms.MessageBox]::Show($txt, 'Aligerar Windows', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question, [System.Windows.Forms.MessageBoxDefaultButton]::Button2)
    if ($resp -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    if (-not (Confirmar-PuntoRestauracion 'antes de aligerar Windows' $script:lblAliEstado)) { return }
    $registro = Get-RegistroAligerar
    $lista = ($ids | ForEach-Object { "'" + $_ + "'" }) -join ','
    $codigo = (Get-Definicion @('Get-CatalogoAligerar', 'Get-ItemsAligerar', 'Set-Aligerar')) + "`r`n`$script:ClavesAnuncios = @('" + ($script:ClavesAnuncios -join "','") + "')`r`nSet-Aligerar -Ids @(" + $lista + ") -Registro '" + $registro.Replace("'", "''") + "'"
    $script:Cargando = $true
    $script:lblAliEstado.Text = 'Aligerando Windows...'
    $script:lblAliEstado.ForeColor = $C_TEXTO2
    $fin = {
        param($salida)
        $script:Cargando = $false
        $bien = @(@($salida) | Where-Object { $_.Ok }).Count
        $mal = @(@($salida) | Where-Object { -not $_.Ok })
        $t = 'Listo: ' + $bien + ' elemento(s) quitados o desactivados.'
        if ($mal.Count -gt 0) { $t = $t + ' No se pudo con: ' + (($mal | ForEach-Object { $_.Nombre }) -join ', ') + '.' }
        $t = $t + ' Reinicie el equipo para notar la memoria liberada.'
        Play-Sonido
        $script:Cargada['aligerar'] = $false
        Cargar-Aligerar
        $script:lblAliEstado.Text = $t
        if ($mal.Count -gt 0) { $script:lblAliEstado.ForeColor = $C_NARANJO } else { $script:lblAliEstado.ForeColor = $C_VERDE }
    }
    if (-not (Iniciar-Trabajo $codigo $fin)) {
        $script:Cargando = $false
        $script:lblAliEstado.Text = 'Hay otra tarea en curso. Intente de nuevo en unos segundos.'
    }
}

function Deshacer-AligerarUI {
    if ($script:Cargando) { return }
    $registro = Get-RegistroAligerar
    if (-not (Test-Path -LiteralPath $registro)) {
        [void][System.Windows.Forms.MessageBox]::Show('No hay cambios de Marea para deshacer.', 'Aligerar Windows')
        return
    }
    $resp = [System.Windows.Forms.MessageBox]::Show('Se volverán a activar los ajustes y servicios que Marea desactivó. ¿Continuar?', 'Deshacer', [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
    if ($resp -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    $r = $null
    try { $r = Deshacer-Aligerar $registro } catch { $r = $null }
    $t = 'Se deshicieron los cambios.'
    if ($null -ne $r -and @($r.Apps).Count -gt 0) {
        $t = $t + ' Para recuperar apps quitadas, búsquelas en Microsoft Store: ' + (@($r.Apps) -join ', ') + '.'
        try { Start-Process 'ms-windows-store://home' } catch { }
    }
    $script:Cargada['aligerar'] = $false
    Cargar-Aligerar
    $script:lblAliEstado.Text = $t
    $script:lblAliEstado.ForeColor = $C_TEXTO
}

function New-VistaAligerar {
    $v = New-Vista 'aligerar'
    $t = New-Object System.Windows.Forms.TableLayoutPanel
    $t.Dock = [System.Windows.Forms.DockStyle]::Fill
    $t.ColumnCount = 1
    $t.RowCount = 4
    $t.BackColor = $C_FONDO
    Add-Columna $t 'pct' 100
    Add-Fila $t 'abs' 108
    Add-Fila $t 'abs' 40
    Add-Fila $t 'pct' 100
    Add-Fila $t 'abs' 56

    $enc = New-Encabezado 'Aligerar Windows' 'Quita lo que Windows trae y corre de fondo sin que usted lo use, para dejar más memoria libre.'
    [void](Add-BotonMedir $enc { $script:Cargada['aligerar'] = $false; Cargar-Aligerar })
    [void]$t.Controls.Add($enc, 0, 0)

    $script:lblAliEstado = New-Object System.Windows.Forms.Label
    $script:lblAliEstado.Text = 'Revisando...'
    $script:lblAliEstado.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
    $script:lblAliEstado.ForeColor = $C_TEXTO2
    $script:lblAliEstado.Dock = [System.Windows.Forms.DockStyle]::Fill
    $script:lblAliEstado.Padding = New-Object System.Windows.Forms.Padding(34, 10, 34, 0)
    [void]$t.Controls.Add($script:lblAliEstado, 0, 1)

    $script:gridAligerar = New-Grilla
    [void]$script:gridAligerar.Columns.Add((Add-Col 'AMarcar' 'Quitar' 64 'check' $mCen))
    [void]$script:gridAligerar.Columns.Add((Add-Col 'ANombre' 'Qué es' 250 'text' $mIzq))
    [void]$script:gridAligerar.Columns.Add((Add-Col 'ATexto' 'Para qué sirve' 400 'text' $mIzq))
    [void]$script:gridAligerar.Columns.Add((Add-Col 'AEstado' 'Estado' 120 'text' $mIzq))
    $script:gridAligerar.Columns['ATexto'].AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
    $script:gridAligerar.Columns['ATexto'].DefaultCellStyle.WrapMode = [System.Windows.Forms.DataGridViewTriState]::True
    $script:gridAligerar.AutoSizeRowsMode = [System.Windows.Forms.DataGridViewAutoSizeRowsMode]::AllCells
    $script:gridAligerar.add_CurrentCellDirtyStateChanged({ try { if ($script:gridAligerar.IsCurrentCellDirty) { $script:gridAligerar.CommitEdit([System.Windows.Forms.DataGridViewDataErrorContexts]::Commit) } } catch { } })
    Add-GrillaConBarra $t $script:gridAligerar 0 2 34
    Add-CasillaOscura $script:gridAligerar 'AMarcar' $C_ACENTO

    $pie = New-Object System.Windows.Forms.Panel
    $pie.Dock = [System.Windows.Forms.DockStyle]::Fill
    $pie.BackColor = $C_FONDO
    $nota = New-Object System.Windows.Forms.Label
    $nota.Text = 'Nada viene marcado. Antes de aplicar, Marea crea un punto de restauración.'
    $nota.Font = New-Object System.Drawing.Font('Segoe UI', 9)
    $nota.ForeColor = $C_TEXTO2
    $nota.AutoSize = $true
    $nota.Location = New-Object System.Drawing.Point(34, 18)
    $bDes = New-Boton 'Deshacer' 120
    $bDes.Size = New-Object System.Drawing.Size(120, 32)
    $bDes.add_Click({ Deshacer-AligerarUI })
    $bAli = New-Boton 'Aligerar' 140
    $bAli.Size = New-Object System.Drawing.Size(140, 32)
    Set-BotonAcento $bAli 9.5
    $bAli.add_Click({ Aplicar-Aligerar })
    $pie.Controls.Add($nota)
    $pie.Controls.Add($bDes)
    $pie.Controls.Add($bAli)
    $pie.Tag = @($bAli, $bDes)
    $pie.add_Layout({
        param($o, $e)
        try {
            $x = [int]$o.ClientSize.Width - 34
            foreach ($b in $o.Tag) { $x = $x - [int]$b.Width; $b.Location = New-Object System.Drawing.Point($x, 12); $x = $x - 10 }
        } catch { }
    })
    [void]$t.Controls.Add($pie, 0, 3)

    $v.Controls.Add($t)
    return $v
}

function New-VistaDrivers {
    $v = New-Vista 'drivers'
    $t = New-Object System.Windows.Forms.TableLayoutPanel
    $t.Dock = [System.Windows.Forms.DockStyle]::Fill
    $t.ColumnCount = 1
    $t.RowCount = 6
    $t.BackColor = $C_FONDO
    Add-Columna $t 'pct' 100
    Add-Fila $t 'abs' 108
    Add-Fila $t 'abs' 30
    Add-Fila $t 'pct' 38
    Add-Fila $t 'abs' 56
    Add-Fila $t 'pct' 62
    Add-Fila $t 'abs' 22

    $enc = New-Encabezado 'Controladores' 'Dispositivos sin controlador, respaldo y limpieza. Funciona también sin Windows Update.'
    [void](Add-BotonMedir $enc { Cargar-Drivers })
    [void]$t.Controls.Add($enc, 0, 0)

    $barra = New-Object System.Windows.Forms.Panel
    $barra.Dock = [System.Windows.Forms.DockStyle]::Fill
    $barra.BackColor = $C_FONDO
    $script:chkEliminar = New-Object System.Windows.Forms.CheckBox
    $script:chkEliminar.Appearance = [System.Windows.Forms.Appearance]::Button
    $script:chkEliminar.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $script:chkEliminar.Size = New-Object System.Drawing.Size(330, 34)
    $script:chkEliminar.Location = New-Object System.Drawing.Point(34, 8)
    $script:chkEliminar.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $script:chkEliminar.UseVisualStyleBackColor = $false
    $script:chkEliminar.Cursor = [System.Windows.Forms.Cursors]::Hand
    $script:chkEliminar.FlatAppearance.BorderSize = 1
    $script:chkEliminar.FlatAppearance.BorderColor = $C_LINEA
    $script:chkEliminar.FlatAppearance.CheckedBackColor = $C_SEL
    $script:chkEliminar.FlatAppearance.MouseOverBackColor = $C_HOVER
    $script:chkEliminar.BackColor = $C_CAMPO
    $script:chkEliminar.ForeColor = $C_TEXTO
    $script:chkEliminar.Font = New-Object System.Drawing.Font('Segoe UI', 9.5, [System.Drawing.FontStyle]::Bold)
    $script:chkEliminar.Text = 'Eliminar drivers repetidos: APAGADO'
    $script:chkEliminar.add_CheckedChanged({
        if ($script:CambiandoToggle) { return }
        if ($script:chkEliminar.Checked) {
            $script:chkEliminar.Text = 'Eliminar drivers repetidos: PRENDIDO'
            $script:chkEliminar.FlatAppearance.BorderColor = $C_ROJO
            $script:chkEliminar.FlatAppearance.CheckedBackColor = [System.Drawing.Color]::FromArgb(46, 214, 96, 84)
            $script:chkEliminar.BackColor = [System.Drawing.Color]::FromArgb(46, 214, 96, 84)
            $script:chkEliminar.ForeColor = $C_TEXTO
            Eliminar-Repetidos
        } else {
            $script:chkEliminar.Text = 'Eliminar drivers repetidos: APAGADO'
            $script:chkEliminar.FlatAppearance.BorderColor = $C_LINEA
            $script:chkEliminar.BackColor = $C_CAMPO
            $script:chkEliminar.ForeColor = $C_TEXTO2
        }
    })
    $script:chkEliminar.Visible = $false
    $barra.Controls.Add($script:chkEliminar)

    $bRespaldo = New-Boton 'Respaldar controladores' 200
    $bRespaldo.Location = New-Object System.Drawing.Point(34, 10)
    $bRespaldo.Size = New-Object System.Drawing.Size(200, 32)
    $bRespaldo.add_Click({ Iniciar-RespaldoDrivers })
    $barra.Controls.Add($bRespaldo)

    $bLimpiar = New-Boton 'Borrar copias viejas' 180
    $bLimpiar.Location = New-Object System.Drawing.Point(244, 10)
    $bLimpiar.Size = New-Object System.Drawing.Size(180, 32)
    $bLimpiar.ForeColor = $C_ROJO
    $bLimpiar.add_Click({
        if ($script:Cargando) { return }
        if ([string]::IsNullOrWhiteSpace($script:RespaldoDrivers)) {
            [void][System.Windows.Forms.MessageBox]::Show('Antes de borrar, pulse "Respaldar controladores". Así, si algo deja de funcionar, puede recuperarlo.', 'Primero un respaldo', [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            return
        }
        Eliminar-Repetidos
    })
    $barra.Controls.Add($bLimpiar)

    $nota = New-Object System.Windows.Forms.Label
    $nota.Text = (T 'Solo borra copias viejas repetidas. Nunca toca el controlador en uso.')
    $nota.Font = New-Object System.Drawing.Font('Segoe UI', 8.5)
    $nota.ForeColor = $C_TEXTO2
    $nota.AutoSize = $false
    $nota.Location = New-Object System.Drawing.Point(440, 18)
    $nota.Size = New-Object System.Drawing.Size(480, 18)
    $nota.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $barra.Controls.Add($nota)

    $script:lblProblemas = New-Object System.Windows.Forms.Label
    $script:lblProblemas.Text = 'Pulse Medir para revisar sus dispositivos.'
    $script:lblProblemas.Font = New-Object System.Drawing.Font('Segoe UI', 9.5, [System.Drawing.FontStyle]::Bold)
    $script:lblProblemas.ForeColor = $C_TEXTO2
    $script:lblProblemas.Dock = [System.Windows.Forms.DockStyle]::Fill
    $script:lblProblemas.Padding = New-Object System.Windows.Forms.Padding(34, 6, 0, 0)
    [void]$t.Controls.Add($script:lblProblemas, 0, 1)

    $script:gridProblemas = New-Grilla
    [void]$script:gridProblemas.Columns.Add((Add-Col 'PDisp' 'Dispositivo' 240 'text' $mIzq))
    [void]$script:gridProblemas.Columns.Add((Add-Col 'PProblema' 'Qué pasa' 200 'text' $mIzq))
    [void]$script:gridProblemas.Columns.Add((Add-Col 'PId' 'Identificador' 240 'text' $mIzq))
    foreach ($b in @(@('PCopiar', 'Copiar', 84), @('PBuscar', 'Buscar', 84))) {
        $cb = New-Object System.Windows.Forms.DataGridViewButtonColumn
        $cb.Name = $b[0]
        $cb.HeaderText = ''
        $cb.Text = $b[1]
        $cb.UseColumnTextForButtonValue = $true
        $cb.Width = $b[2]
        $cb.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $cb.DefaultCellStyle.BackColor = $C_CAMPO
        $cb.DefaultCellStyle.ForeColor = $C_TEXTO
        $cb.DefaultCellStyle.SelectionBackColor = $C_CAMPO
        [void]$script:gridProblemas.Columns.Add($cb)
        Add-BotonColumna $script:gridProblemas $b[0]
    }
    $script:gridProblemas.Columns['PId'].AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
    $script:gridProblemas.add_CellContentClick({
        param($o, $e)
        try {
            if ($e.RowIndex -lt 0) { return }
            $d = $script:gridProblemas.Rows[$e.RowIndex].Tag
            if ($null -eq $d -or [string]::IsNullOrWhiteSpace([string]$d.Id)) { return }
            $col = $script:gridProblemas.Columns[$e.ColumnIndex].Name
            if ($col -eq 'PCopiar') {
                [System.Windows.Forms.Clipboard]::SetText([string]$d.Id)
                $script:lblDrvEstado.Text = 'Identificador copiado. Péguelo en la página del fabricante para encontrar el controlador.'
                $script:lblDrvEstado.ForeColor = $C_TEXTO
            } elseif ($col -eq 'PBuscar') {
                Start-Process ('https://www.catalog.update.microsoft.com/Search.aspx?q=' + [uri]::EscapeDataString([string]$d.Id))
            }
        } catch { }
    })
    Add-GrillaConBarra $t $script:gridProblemas 0 2 34
    [void]$t.Controls.Add($barra, 0, 3)

    $script:gridDrivers = New-Grilla
    [void]$script:gridDrivers.Columns.Add((Add-Col 'Paquete' 'Paquete' 88 'text' $mIzq))
    [void]$script:gridDrivers.Columns.Add((Add-Col 'Dispositivo' 'Dispositivo' 230 'text' $mIzq))
    [void]$script:gridDrivers.Columns.Add((Add-Col 'Proveedor' 'Proveedor' 130 'text' $mIzq))
    [void]$script:gridDrivers.Columns.Add((Add-Col 'Clase' 'Clase' 108 'text' $mIzq))
    [void]$script:gridDrivers.Columns.Add((Add-Col 'Version' 'Version' 108 'text' $mIzq))
    [void]$script:gridDrivers.Columns.Add((Add-Col 'Fecha' 'Fecha' 84 'text' $mIzq))
    [void]$script:gridDrivers.Columns.Add((Add-Col 'Estado' 'Estado' 128 'text' $mIzq))
    $script:gridDrivers.Columns['Dispositivo'].AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
    Add-GrillaConBarra $t $script:gridDrivers 0 4 34

    $script:lblDrvEstado = New-Object System.Windows.Forms.Label
    $script:lblDrvEstado.Text = 'Sin leer todavía.'
    $script:lblDrvEstado.Font = New-Object System.Drawing.Font('Segoe UI', 8.5)
    $script:lblDrvEstado.ForeColor = $C_TEXTO2
    $script:lblDrvEstado.AutoSize = $false
    $script:lblDrvEstado.Location = New-Object System.Drawing.Point(24, 2)
    $script:lblDrvEstado.Size = New-Object System.Drawing.Size(880, 18)
    $script:lblDrvEstado.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    [void]$t.Controls.Add($script:lblDrvEstado, 0, 5)

    $v.Controls.Add($t)
    return $v
}

function Set-EstiloPestana {
    param($Pest, [bool]$Activa)
    try {
        if ($null -eq $Pest) { return }
        if ($Activa) {
            $Pest.BackColor = $C_CAMPO
            $Pest.ForeColor = $C_ACENTO
            $Pest.FlatAppearance.BorderColor = $C_ACENTO
        } else {
            $Pest.BackColor = $C_FONDO
            $Pest.ForeColor = $C_TEXTO2
            $Pest.FlatAppearance.BorderColor = $C_LINEA
        }
    } catch { }
}

function Mostrar-BoostSeccion {
    param([string]$Cual)
    try {
        if ($null -ne $script:SecBoostCache) { $script:SecBoostCache.Visible = ($Cual -eq 'cache') }
        if ($null -ne $script:SecBoostRam) { $script:SecBoostRam.Visible = ($Cual -eq 'ram') }
    } catch { }
}

function New-VistaBoost {
    $v = New-Vista 'boost'
    $t = New-Object System.Windows.Forms.TableLayoutPanel
    $t.Dock = [System.Windows.Forms.DockStyle]::Fill
    $t.ColumnCount = 1
    $t.RowCount = 2
    $t.BackColor = $C_FONDO
    Add-Columna $t 'pct' 100
    Add-Fila $t 'abs' 54
    Add-Fila $t 'pct' 100

    # --- pestanas: cache / memoria
    $pest = New-Object System.Windows.Forms.Panel
    $pest.Dock = [System.Windows.Forms.DockStyle]::Fill
    $pest.BackColor = $C_FONDO

    $rCache = New-Object System.Windows.Forms.RadioButton
    $rCache.Appearance = [System.Windows.Forms.Appearance]::Button
    $rCache.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $rCache.UseVisualStyleBackColor = $false
    $rCache.Text = (T 'Cache y archivos')
    $rCache.Font = New-Object System.Drawing.Font('Segoe UI', 9.5, [System.Drawing.FontStyle]::Bold)
    $rCache.Size = New-Object System.Drawing.Size(190, 34)
    $rCache.Location = New-Object System.Drawing.Point(34, 10)
    $rCache.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $rCache.Cursor = [System.Windows.Forms.Cursors]::Hand
    $rCache.FlatAppearance.BorderSize = 1
    $rCache.FlatAppearance.CheckedBackColor = $C_CAMPO
    $rCache.FlatAppearance.MouseOverBackColor = $C_HOVER
    $rCache.Checked = $true
    Set-EstiloPestana $rCache $true
    $rCache.add_CheckedChanged({
        param($o, $e)
        try {
            Set-EstiloPestana $o ([bool]$o.Checked)
            if ($o.Checked) { Mostrar-BoostSeccion 'cache' }
        } catch { }
    })

    $rRam = New-Object System.Windows.Forms.RadioButton
    $rRam.Appearance = [System.Windows.Forms.Appearance]::Button
    $rRam.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $rRam.UseVisualStyleBackColor = $false
    $rRam.Text = (T 'Memoria RAM')
    $rRam.Font = New-Object System.Drawing.Font('Segoe UI', 9.5, [System.Drawing.FontStyle]::Bold)
    $rRam.Size = New-Object System.Drawing.Size(170, 34)
    $rRam.Location = New-Object System.Drawing.Point(234, 10)
    $rRam.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $rRam.Cursor = [System.Windows.Forms.Cursors]::Hand
    $rRam.FlatAppearance.BorderSize = 1
    $rRam.FlatAppearance.CheckedBackColor = $C_CAMPO
    $rRam.FlatAppearance.MouseOverBackColor = $C_HOVER
    Set-EstiloPestana $rRam $false
    $rRam.add_CheckedChanged({
        param($o, $e)
        try {
            Set-EstiloPestana $o ([bool]$o.Checked)
            if ($o.Checked) { Mostrar-BoostSeccion 'ram' }
        } catch { }
    })

    $pest.Controls.Add($rCache)
    $pest.Controls.Add($rRam)
    [void]$t.Controls.Add($pest, 0, 0)

    $hostSec = New-Object System.Windows.Forms.Panel
    $hostSec.Dock = [System.Windows.Forms.DockStyle]::Fill
    $hostSec.BackColor = $C_FONDO

    # ---------------------------------------------------------- cache
    $sec1 = New-Object System.Windows.Forms.Panel
    $sec1.Dock = [System.Windows.Forms.DockStyle]::Fill
    $sec1.BackColor = $C_FONDO

    $cab1 = New-Object System.Windows.Forms.Panel
    $cab1.Dock = [System.Windows.Forms.DockStyle]::Top
    $cab1.Height = 44
    $cab1.BackColor = $C_FONDO
    $s1 = New-Object System.Windows.Forms.Label
    $s1.Text = (T 'Elija qué limpiar. Nada se elimina sin su confirmación.')
    $s1.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
    $s1.ForeColor = $C_TEXTO2
    $s1.AutoSize = $false
    $s1.Location = New-Object System.Drawing.Point(36, 12)
    $s1.Size = New-Object System.Drawing.Size(620, 20)
    $cab1.Controls.Add($s1)
    [void](Add-BotonMedir $cab1 { Cargar-Boost } 7)

    $pie1 = New-Object System.Windows.Forms.Label
    $pie1.Text = 'Sin medir todavía.'
    $pie1.Font = New-Object System.Drawing.Font('Segoe UI', 8.75)
    $pie1.ForeColor = $C_TEXTO2
    $pie1.AutoSize = $false
    $pie1.Dock = [System.Windows.Forms.DockStyle]::Bottom
    $pie1.Height = 24
    $pie1.Padding = New-Object System.Windows.Forms.Padding(34, 6, 0, 0)
    $script:lblBoEstado = $pie1

    $cuerpo1 = New-Object System.Windows.Forms.TableLayoutPanel
    $cuerpo1.Dock = [System.Windows.Forms.DockStyle]::Fill
    $cuerpo1.ColumnCount = 2
    $cuerpo1.RowCount = 1
    $cuerpo1.BackColor = $C_FONDO
    Add-Columna $cuerpo1 'abs' 290
    Add-Columna $cuerpo1 'pct' 100
    Add-Fila $cuerpo1 'pct' 100

    $hero1 = New-Object System.Windows.Forms.Panel
    $hero1.Dock = [System.Windows.Forms.DockStyle]::Fill
    $hero1.BackColor = $C_FONDO
    $hero1.Padding = New-Object System.Windows.Forms.Padding(34, 0, 0, 0)
    $script:picPescador = Nueva-Animacion 'home'
    $hero1.Controls.Add($script:picPescador)
    $pieHero1 = New-Object System.Windows.Forms.Panel
    $pieHero1.Dock = [System.Windows.Forms.DockStyle]::Bottom
    $pieHero1.Height = 62
    $pieHero1.BackColor = $C_FONDO
    $hero1.Controls.Add($pieHero1)
    $script:btnBoLimpiar = New-BotonPrimario 'Limpiar selección' 250 44
    $script:btnBoLimpiar.add_Click({ Limpiar-Boost })
    $pieHero1.Controls.Add($script:btnBoLimpiar)
    Ubicar-En $pieHero1 $script:btnBoLimpiar 'centro'
    [void]$cuerpo1.Controls.Add($hero1, 0, 0)

    $script:gridBoost = New-Grilla
    [void]$script:gridBoost.Columns.Add((Add-Col 'Limpiar' '' 44 'check' $mCen))
    [void]$script:gridBoost.Columns.Add((Add-Col 'Nombre' 'Elemento' 140 'text' $mIzq))
    [void]$script:gridBoost.Columns.Add((Add-Col 'Detalle' 'Qué ocurre al borrar' 118 'text' $mIzq))
    [void]$script:gridBoost.Columns.Add((Add-Col 'Tamano' 'Ocupa' 64 'text' $mDer))
    [void]$script:gridBoost.Columns.Add((Add-Col 'Admin' 'Admin' 44 'text' $mCen))
    [void]$script:gridBoost.Columns.Add((Add-Col 'Estado' 'Estado' 90 'text' $mIzq))
    $script:gridBoost.Columns['Detalle'].AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
    Add-GrillaConBarra $cuerpo1 $script:gridBoost 1 0 12
    Add-CasillaOscura $script:gridBoost 'Limpiar' $C_ACENTO
    $script:gridBoost.Columns['Admin'].Visible = $false
    $script:gridBoost.Columns['Nombre'].Width = 160
    foreach ($nombreCol in @('Nombre', 'Detalle')) { $script:gridBoost.Columns[$nombreCol].DefaultCellStyle.WrapMode = [System.Windows.Forms.DataGridViewTriState]::True }
    $script:gridBoost.AutoSizeRowsMode = [System.Windows.Forms.DataGridViewAutoSizeRowsMode]::AllCells

    $sec1.Controls.Add($cuerpo1)
    $sec1.Controls.Add($cab1)
    $sec1.Controls.Add($pie1)

    # ---------------------------------------------------------- memoria RAM
    $sec2 = New-Object System.Windows.Forms.Panel
    $sec2.Dock = [System.Windows.Forms.DockStyle]::Fill
    $sec2.BackColor = $C_FONDO

    $cab2 = New-Object System.Windows.Forms.Panel
    $cab2.Dock = [System.Windows.Forms.DockStyle]::Top
    $cab2.Height = 44
    $cab2.BackColor = $C_FONDO
    $s2 = New-Object System.Windows.Forms.Label
    $s2.Text = (T 'Libere memoria solo de los programas que usted marque.')
    $s2.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
    $s2.ForeColor = $C_TEXTO2
    $s2.AutoSize = $false
    $s2.Location = New-Object System.Drawing.Point(36, 12)
    $s2.Size = New-Object System.Drawing.Size(620, 20)
    $cab2.Controls.Add($s2)
    [void](Add-BotonMedir $cab2 { Cargar-Memoria } 7)

    $pie2 = New-Object System.Windows.Forms.Label
    $pie2.Text = 'El efecto es temporal: cada programa recupera memoria al usarse.'
    $pie2.Font = New-Object System.Drawing.Font('Segoe UI', 8.75)
    $pie2.ForeColor = $C_TEXTO2
    $pie2.AutoSize = $false
    $pie2.Dock = [System.Windows.Forms.DockStyle]::Bottom
    $pie2.Height = 24
    $pie2.Padding = New-Object System.Windows.Forms.Padding(34, 6, 0, 0)
    $script:lblMemEstado = $pie2

    $cuerpo2 = New-Object System.Windows.Forms.TableLayoutPanel
    $cuerpo2.Dock = [System.Windows.Forms.DockStyle]::Fill
    $cuerpo2.ColumnCount = 2
    $cuerpo2.RowCount = 1
    $cuerpo2.BackColor = $C_FONDO
    Add-Columna $cuerpo2 'abs' 290
    Add-Columna $cuerpo2 'pct' 100
    Add-Fila $cuerpo2 'pct' 100

    $hero2 = New-Object System.Windows.Forms.Panel
    $hero2.Dock = [System.Windows.Forms.DockStyle]::Fill
    $hero2.BackColor = $C_FONDO
    $hero2.Padding = New-Object System.Windows.Forms.Padding(34, 0, 0, 0)
    $script:picBallenas = Nueva-Animacion 'ballenas'
    $hero2.Controls.Add($script:picBallenas)

    $chip = New-Object System.Windows.Forms.Panel
    $chip.Dock = [System.Windows.Forms.DockStyle]::Top
    $chip.Height = 58
    $chip.BackColor = $C_PANEL
    $script:lblRam = New-Object System.Windows.Forms.Label
    $script:lblRam.Text = 'RAM: midiendo...'
    $script:lblRam.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
    $script:lblRam.ForeColor = $C_TEXTO
    $script:lblRam.AutoSize = $false
    $script:lblRam.Location = New-Object System.Drawing.Point(14, 10)
    $script:lblRam.Size = New-Object System.Drawing.Size(266, 40)
    $chip.Controls.Add($script:lblRam)
    $hero2.Controls.Add($chip)

    $pieHero2 = New-Object System.Windows.Forms.Panel
    $pieHero2.Dock = [System.Windows.Forms.DockStyle]::Bottom
    $pieHero2.Height = 62
    $pieHero2.BackColor = $C_FONDO
    $hero2.Controls.Add($pieHero2)
    $script:btnRam = New-BotonPrimario 'Liberar memoria' 250 44
    $script:btnRam.add_Click({ Liberar-Memoria })
    $pieHero2.Controls.Add($script:btnRam)
    Ubicar-En $pieHero2 $script:btnRam 'centro'
    [void]$cuerpo2.Controls.Add($hero2, 0, 0)

    $script:gridMem = New-Grilla
    $colIconoMem = New-Object System.Windows.Forms.DataGridViewImageColumn
    $colIconoMem.Name = 'IconoMem'
    $colIconoMem.HeaderText = ''
    $colIconoMem.Width = 34
    $colIconoMem.ImageLayout = [System.Windows.Forms.DataGridViewImageCellLayout]::Zoom
    $colIconoMem.SortMode = [System.Windows.Forms.DataGridViewColumnSortMode]::NotSortable
    $colIconoMem.ReadOnly = $true
    $colIconoMem.DefaultCellStyle.NullValue = $null
    $colIconoMem.DefaultCellStyle.Alignment = $mCen
    [void]$script:gridMem.Columns.Add((Add-Col 'Marca' '' 44 'check' $mCen))
    [void]$script:gridMem.Columns.Add($colIconoMem)
    [void]$script:gridMem.Columns.Add((Add-Col 'Proceso' 'Programa' 240 'text' $mIzq))
    [void]$script:gridMem.Columns.Add((Add-Col 'Antes' 'RAM en uso' 120 'text' $mDer))
    $script:gridMem.Columns['Proceso'].AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
    Add-GrillaConBarra $cuerpo2 $script:gridMem 1 0 12
    Add-CasillaOscura $script:gridMem 'Marca' $C_ACENTO
    $script:gridMem.add_CurrentCellDirtyStateChanged({ param($o, $e) if ($o.IsCurrentCellDirty) { [void]$o.CommitEdit([System.Windows.Forms.DataGridViewDataErrorContexts]::Commit) } })

    $sec2.Controls.Add($cuerpo2)
    $sec2.Controls.Add($cab2)
    $sec2.Controls.Add($pie2)

    $hostSec.Controls.Add($sec2)
    $hostSec.Controls.Add($sec1)
    [void]$t.Controls.Add($hostSec, 0, 1)

    $script:SecBoostCache = $sec1
    $script:SecBoostRam = $sec2
    $sec2.Visible = $false

    $script:EsAdmin = Test-EsAdmin
    $items = Get-ItemsBoost
    foreach ($it in $items) {
        $i = $script:gridBoost.Rows.Add()
        $r = $script:gridBoost.Rows[$i]
        $r.Tag = $it
        $r.Cells['Nombre'].Value = [string]$it.Nombre
        $r.Cells['Detalle'].Value = [string]$it.Efecto
        $r.Cells['Detalle'].ToolTipText = [string]$it.Efecto
        $r.Cells['Tamano'].Value = '...'
        $r.Cells['Admin'].Value = $(if ($it.Admin) { 'si' } else { '' })
        $r.Cells['Estado'].Value = ''
        if ($it.Admin -and -not $script:EsAdmin) {
            $r.Cells['Limpiar'].Value = $false
            $r.Cells['Limpiar'].ReadOnly = $true
            $r.Cells['Estado'].Value = 'necesita admin'
        } else {
            $r.Cells['Limpiar'].Value = $false
        }
    }

    $v.Controls.Add($t)
    return $v
}

# ---------------------------------------------------------------------
#  Game Center: juegos instalados.
# ---------------------------------------------------------------------
function Get-JuegosInstalados {
    $juegos = New-Object System.Collections.ArrayList
    $vistos = @{}
    $launchers = @('steam', 'epic games launcher', 'gog galaxy', 'battle.net', 'blizzard battle.net', 'riot client', 'riot games', 'ubisoft connect', 'ea app', 'origin', 'playnite')

    function Agregar {
        param($Nombre, $Launcher, $Carpeta, $Exe, $Tamano, $Lanzar, $Tipo)
        if ([string]::IsNullOrWhiteSpace($Nombre)) { return }
        if ([string]::IsNullOrWhiteSpace($Carpeta)) { return }
        $limpio = $Nombre.Trim()
        foreach ($l in $launchers) {
            if ($limpio.ToLower() -eq $l) { return }
        }
        $clave = $Carpeta.TrimEnd('\').ToLower()
        if ($vistos.ContainsKey($clave)) { return }
        $vistos[$clave] = 1
        [void]$juegos.Add([pscustomobject]@{
            Nombre = $limpio
            Launcher = [string]$Launcher
            Carpeta = [string]$Carpeta
            Exe = [string]$Exe
            Tamano = [int64]$Tamano
            Lanzar = [string]$Lanzar
            Tipo = [string]$Tipo
        })
    }

    # Steam
    try {
        $rutas = @()
        foreach ($clave in @('HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam')) {
            try {
                $p = Get-ItemProperty -Path $clave -ErrorAction Stop
                if ($p.SteamPath) { $rutas += [string]$p.SteamPath }
                if ($p.InstallPath) { $rutas += [string]$p.InstallPath }
            } catch { }
        }
        $librerias = @()
        foreach ($r in $rutas) {
            if ([string]::IsNullOrWhiteSpace($r)) { continue }
            $r = $r.Replace('/', '\')
            $librerias += $r
            $vdf = Join-Path $r 'steamapps\libraryfolders.vdf'
            if (Test-Path -LiteralPath $vdf) {
                try {
                    $txt = [IO.File]::ReadAllText($vdf)
                    foreach ($m in [regex]::Matches($txt, '"path"\s+"([^"]+)"')) {
                        $q = $m.Groups[1].Value.Replace('\\', '\')
                        if (-not [string]::IsNullOrWhiteSpace($q)) { $librerias += $q }
                    }
                } catch { }
            }
        }
        foreach ($lib in ($librerias | Sort-Object -Unique)) {
            $acfs = @()
            try { $acfs = Get-ChildItem -LiteralPath (Join-Path $lib 'steamapps') -Filter '*.acf' -File -ErrorAction SilentlyContinue } catch { }
            foreach ($acf in $acfs) {
                try {
                    $txt = [IO.File]::ReadAllText($acf.FullName)
                    $nombre = ''
                    $dir = ''
                    $tam = [int64]0
                    $idApp = ''
                    $m1 = [regex]::Match($txt, '"name"\s+"([^"]*)"'); if ($m1.Success) { $nombre = $m1.Groups[1].Value }
                    $m2 = [regex]::Match($txt, '"installdir"\s+"([^"]*)"'); if ($m2.Success) { $dir = $m2.Groups[1].Value }
                    $m3 = [regex]::Match($txt, '"SizeOnDisk"\s+"(\d+)"'); if ($m3.Success) { $tam = [int64]$m3.Groups[1].Value }
                    $m4 = [regex]::Match($txt, '"appid"\s+"(\d+)"'); if ($m4.Success) { $idApp = $m4.Groups[1].Value }
                    if ([string]::IsNullOrWhiteSpace($idApp)) { $idApp = $acf.BaseName }
                    if ([string]::IsNullOrWhiteSpace($dir)) { continue }
                    $carpeta = Join-Path (Join-Path $lib 'steamapps\common') $dir
                    if (-not (Test-Path -LiteralPath $carpeta)) { continue }
                    $lanzar = 'steam://rungameid/' + $idApp
                    Agregar $nombre 'Steam' $carpeta '' $tam $lanzar 'url'
                } catch { }
            }
        }
    } catch { }

    # Epic
    try {
        $manifiestos = Join-Path ([string]$env:ProgramData) 'Epic\EpicGamesLauncher\Data\Manifests'
        $items = @()
        try { $items = Get-ChildItem -LiteralPath $manifiestos -Filter '*.item' -File -ErrorAction SilentlyContinue } catch { }
        foreach ($it in $items) {
            try {
                $j = [IO.File]::ReadAllText($it.FullName) | ConvertFrom-Json
                $carpeta = [string]$j.InstallLocation
                if ([string]::IsNullOrWhiteSpace($carpeta)) { continue }
                if (-not (Test-Path -LiteralPath $carpeta)) { continue }
                $exe = ''
                if ($j.LaunchExecutable) { $exe = Join-Path $carpeta ([string]$j.LaunchExecutable) }
                $lanzar = ''
                if ($j.AppName) { $lanzar = 'com.epicgames.launcher://apps/' + [string]$j.AppName + '?action=launch&silent=true' }
                Agregar ([string]$j.DisplayName) 'Epic' $carpeta $exe 0 $lanzar 'url'
            } catch { }
        }
    } catch { }

    # GOG
    foreach ($base in @('HKLM:\SOFTWARE\WOW6432Node\GOG.com\Games', 'HKLM:\SOFTWARE\GOG.com\Games')) {
        try {
            $claves = Get-ChildItem -Path $base -ErrorAction Stop
            foreach ($k in $claves) {
                try {
                    $p = Get-ItemProperty -Path $k.PSPath -ErrorAction SilentlyContinue
                    if ($null -eq $p) { continue }
                    $carpeta = [string]$p.path
                    if ([string]::IsNullOrWhiteSpace($carpeta)) { continue }
                    if (-not (Test-Path -LiteralPath $carpeta)) { continue }
                    $exe = ''
                    if ($p.exe) { $exe = Join-Path $carpeta ([string]$p.exe) }
                    Agregar ([string]$p.gameName) 'GOG' $carpeta $exe 0 '' 'exe'
                } catch { }
            }
        } catch { }
    }

    # Battle.net
    foreach ($base in @('HKLM:\SOFTWARE\WOW6432Node\Blizzard Entertainment', 'HKLM:\SOFTWARE\Blizzard Entertainment')) {
        try {
            $claves = Get-ChildItem -Path $base -ErrorAction Stop
            foreach ($k in $claves) {
                if ($k.PSChildName -match '(?i)launcher|battle\.net|blizzard') { continue }
                try {
                    $p = Get-ItemProperty -Path $k.PSPath -ErrorAction SilentlyContinue
                    if ($null -eq $p -or -not $p.InstallPath) { continue }
                    $carpeta = [string]$p.InstallPath
                    if (-not (Test-Path -LiteralPath $carpeta)) { continue }
                    Agregar $k.PSChildName 'Battle.net' $carpeta '' 0 '' 'exe'
                } catch { }
            }
        } catch { }
    }

    # Riot
    try {
        $riot = 'C:\Riot Games'
        if (Test-Path -LiteralPath $riot) {
            foreach ($d in (Get-ChildItem -LiteralPath $riot -Directory -ErrorAction SilentlyContinue)) {
                if ($d.Name -match '(?i)riot client') { continue }
                $exe = ''
                try {
                    $posible = Get-ChildItem -LiteralPath $d.FullName -Filter '*.exe' -File -Recurse -Depth 2 -ErrorAction SilentlyContinue | Select-Object -First 1
                    if ($null -ne $posible) { $exe = $posible.FullName }
                } catch { }
                Agregar $d.Name 'Riot' $d.FullName $exe 0 '' 'exe'
            }
        }
    } catch { }

    # Elegir el .exe de cada juego para mostrar su icono.
    $lista = @($juegos | Where-Object { $_.Nombre -notmatch '(?i)redistributable|steamworks common|^proton |steam linux runtime' })
    foreach ($j in $lista) {
        $icono = [string]$j.Exe
        try {
            if ([string]::IsNullOrWhiteSpace($icono) -or -not (Test-Path -LiteralPath $icono)) {
                $icono = ''
                $exes = @(Get-ChildItem -LiteralPath $j.Carpeta -Filter '*.exe' -File -Recurse -Depth 2 -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -notmatch '(?i)unins|crash|redist|setup|install|report|helper|easyanticheat|dxwebsetup|vc_?redist' })
                if ($exes.Count -gt 0) {
                    $clave = ([string]$j.Nombre) -replace '[^A-Za-z0-9]', ''
                    $mejor = $exes | Where-Object { $b = $_.BaseName -replace '[^A-Za-z0-9]', ''; $b.Length -ge 4 -and $clave -like ('*' + $b + '*') } | Select-Object -First 1
                    if ($null -eq $mejor) { $mejor = $exes | Sort-Object Length -Descending | Select-Object -First 1 }
                    $icono = [string]$mejor.FullName
                }
            }
        } catch { $icono = '' }
        $j | Add-Member -NotePropertyName ExeIcono -NotePropertyValue $icono -Force
    }

    return [pscustomobject]@{ Juegos = $lista }
}

function Cargar-Juegos {
    if ($script:Cargando) { return }
    $script:Cargando = $true
    $script:lblJuEstado.Text = 'Buscando juegos instalados...'
    $script:lblJuEstado.ForeColor = $C_TEXTO2
    $codigo = (Get-Definicion @('Get-JuegosInstalados')) + "`r`nGet-JuegosInstalados"
    $fin = {
        param($salida)
        $script:Cargando = $false
        $datos = $null
        try { $datos = @($salida)[0] } catch { $datos = $null }
        if ($null -eq $datos) {
            $script:lblJuEstado.Text = 'No pude leer la lista de juegos.'
            $script:lblJuEstado.ForeColor = $C_ROJO
            return
        }
        $script:gridJuegos.Rows.Clear()
        $n = 0
        foreach ($j in ($datos.Juegos | Sort-Object Nombre)) {
            $i = $script:gridJuegos.Rows.Add()
            $r = $script:gridJuegos.Rows[$i]
            $r.Tag = $j
            try {
                if (-not [string]::IsNullOrWhiteSpace([string]$j.ExeIcono)) {
                    $bmpJ = Get-IconoHD ([string]$j.ExeIcono) 64
                    if ($null -ne $bmpJ) { $r.Cells['IconoJuego'].Value = $bmpJ }
                }
            } catch { }
            $r.Cells['Juego'].Value = [string]$j.Nombre
            $r.Cells['Launcher'].Value = [string]$j.Launcher
            $r.Cells['Carpeta'].Value = [string]$j.Carpeta
            if ([int64]$j.Tamano -gt 0) { $r.Cells['Tamano'].Value = (Format-Tamano ([int64]$j.Tamano)) } else { $r.Cells['Tamano'].Value = '' }
            $n = $n + 1
        }
        if ($n -eq 0) {
            $script:lblJuEstado.Text = 'No encontre juegos instalados por Steam, Epic, GOG, Battle.net ni Riot en este PC.'
            $script:lblJuEstado.ForeColor = $C_TEXTO2
        } else {
            $script:lblJuEstado.Text = ($n.ToString() + ' juego(s) encontrados.')
            $script:lblJuEstado.ForeColor = $C_TEXTO
        }
    }
    $ok = Iniciar-Trabajo $codigo $fin
    if (-not $ok) {
        $script:Cargando = $false
        $script:lblJuEstado.Text = 'Hay otra tarea en curso. Intente de nuevo en unos segundos.'
        return
    }
    $script:Cargada['games'] = $true
}

function Abrir-Carpeta {
    param([string]$Carpeta, [string]$Exe)
    try {
        if (-not [string]::IsNullOrWhiteSpace($Exe) -and (Test-Path -LiteralPath $Exe -PathType Leaf)) {
            Start-Process -FilePath 'explorer.exe' -ArgumentList ('/select,"' + $Exe + '"')
            return
        }
    } catch { }
    try {
        if (-not [string]::IsNullOrWhiteSpace($Carpeta) -and (Test-Path -LiteralPath $Carpeta)) {
            Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + $Carpeta + '"')
        }
    } catch { }
}

$script:ModoJuego = $true
$script:MJ = $null
$script:RelojJuego = $null

# Baja la prioridad de las apps con ventana. No cierra ni borra nada.
function Iniciar-ModoJuego {
    param($Juego)
    Terminar-ModoJuego
    $protegidas = '^(explorer|dwm|audiodg|discord|steam|steamwebhelper|steamservice|epicgameslauncher|riotclient.*|battle\.net|galaxyclient|obs.*|nvidia.*|amd.*|radeon.*|vgc|vgtray|easyanticheat.*|beservice|textinputhost|applicationframehost|shellexperiencehost)$'
    $bajadas = New-Object System.Collections.ArrayList
    try {
        $todos = @(Get-Process -ErrorAction SilentlyContinue)
        $conVentana = @{}
        foreach ($p in $todos) { if ([long]$p.MainWindowHandle -ne 0) { $conVentana[$p.ProcessName] = 1 } }
        $sesion = (Get-Process -Id $PID).SessionId
        foreach ($p in $todos) {
            try {
                if ($p.Id -eq $PID -or $p.SessionId -ne $sesion) { continue }
                if (-not $conVentana.ContainsKey($p.ProcessName) -or $p.ProcessName -match $protegidas) { continue }
                if ([string]$p.PriorityClass -ne 'Normal') { continue }
                $p.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::BelowNormal
                [void]$bajadas.Add($p)
            } catch { }
        }
    } catch { }
    $script:MJ = @{ Carpeta = ([string]$Juego.Carpeta).TrimEnd('\') + '\'; Bajadas = $bajadas; Visto = $false; SinJuego = 0; Inicio = (Get-Date); Ventana = $form.WindowState }
    try { (New-Object -ComObject Shell.Application).MinimizeAll() } catch { }
    try { $form.WindowState = [System.Windows.Forms.FormWindowState]::Minimized } catch { }
    try { if ($null -ne $script:RelojAnim) { $script:RelojAnim.Stop() } } catch { }
    if ($null -eq $script:RelojJuego) {
        $script:RelojJuego = New-Object System.Windows.Forms.Timer
        $script:RelojJuego.Interval = 5000
        $script:RelojJuego.add_Tick({ Vigilar-Juego })
    }
    $script:RelojJuego.Start()
}

function Vigilar-Juego {
    if ($null -eq $script:MJ) { return }
    try {
        $corriendo = $false
        foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
            try {
                if ($p.Path -and $p.Path.StartsWith($script:MJ.Carpeta, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $corriendo = $true
                    if ([string]$p.PriorityClass -eq 'Normal') { $p.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::AboveNormal }
                }
            } catch { }
        }
        if ($corriendo) {
            $script:MJ.Visto = $true
            $script:MJ.SinJuego = 0
            return
        }
        if ($script:MJ.Visto) {
            $script:MJ.SinJuego = $script:MJ.SinJuego + 1
            if ($script:MJ.SinJuego -ge 3) { Terminar-ModoJuego }
        } elseif (((Get-Date) - $script:MJ.Inicio).TotalMinutes -ge 5) {
            Terminar-ModoJuego
        }
    } catch { }
}

# Devuelve todo a como estaba.
function Terminar-ModoJuego {
    if ($null -eq $script:MJ) { return }
    $estado = $script:MJ
    $script:MJ = $null
    try { if ($null -ne $script:RelojJuego) { $script:RelojJuego.Stop() } } catch { }
    foreach ($p in $estado.Bajadas) {
        try { $p.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::Normal } catch { }
    }
    try { $form.WindowState = $estado.Ventana } catch { }
    try { if ($null -ne $script:RelojAnim) { $script:RelojAnim.Start() } } catch { }
}

function Abrir-Juego {
    param($Juego)
    if ($null -eq $Juego) { return }
    try {
        if ($script:ModoJuego) { Iniciar-ModoJuego $Juego }
        if ([string]$Juego.Tipo -eq 'url' -and -not [string]::IsNullOrWhiteSpace([string]$Juego.Lanzar)) {
            Start-Process ([string]$Juego.Lanzar)
            return
        }
        if (-not [string]::IsNullOrWhiteSpace([string]$Juego.Exe) -and (Test-Path -LiteralPath ([string]$Juego.Exe))) {
            Start-Process -FilePath ([string]$Juego.Exe) -WorkingDirectory ([string]$Juego.Carpeta)
        }
    } catch { }
}

function New-VistaJuegos {
    $v = New-Vista 'games'
    $t = New-Object System.Windows.Forms.TableLayoutPanel
    $t.Dock = [System.Windows.Forms.DockStyle]::Fill
    $t.ColumnCount = 1
    $t.RowCount = 4
    $t.BackColor = $C_FONDO
    Add-Columna $t 'pct' 100
    Add-Fila $t 'abs' 108
    Add-Fila $t 'abs' 36
    Add-Fila $t 'abs' 46
    Add-Fila $t 'pct' 100

    $enc = New-Encabezado 'Juegos' 'Los juegos que tengas instalados por Steam, Epic, GOG, Battle.net o Riot.'
    [void]$t.Controls.Add($enc, 0, 0)

    $nota = New-Nota 'Solo juegos de esas tiendas. El tamaño se muestra cuando la tienda lo informa (Steam); en las demás queda vacío porque Windows no lo guarda.' 30
    [void]$t.Controls.Add($nota, 0, 1)

    $barra = New-Object System.Windows.Forms.Panel
    $barra.Dock = [System.Windows.Forms.DockStyle]::Fill
    $barra.BackColor = $C_FONDO
    $bBuscar = New-Boton 'Buscar juegos' 160
    $bBuscar.Location = New-Object System.Drawing.Point(22, 4)
    $bBuscar.add_Click({ Cargar-Juegos })
    $barra.Controls.Add($bBuscar)
    $script:lblJuEstado = New-Object System.Windows.Forms.Label
    $script:lblJuEstado.Text = 'Sin buscar todavía.'
    $script:lblJuEstado.Font = New-Object System.Drawing.Font('Segoe UI', 9)
    $script:lblJuEstado.ForeColor = $C_TEXTO2
    $script:lblJuEstado.AutoSize = $false
    $chkModo = New-Object System.Windows.Forms.CheckBox
    $chkModo.Text = 'Modo juego: dejar lo demás en segundo plano'
    $chkModo.Checked = $script:ModoJuego
    $chkModo.Font = New-Object System.Drawing.Font('Segoe UI', 9)
    $chkModo.ForeColor = $C_TEXTO
    $chkModo.AutoSize = $true
    $chkModo.Location = New-Object System.Drawing.Point(200, 10)
    $chkModo.add_CheckedChanged({ param($c) $script:ModoJuego = [bool]$c.Checked })
    $barra.Controls.Add($chkModo)
    $script:lblJuEstado.Location = New-Object System.Drawing.Point(530, 11)
    $script:lblJuEstado.Size = New-Object System.Drawing.Size(380, 20)
    $barra.Controls.Add($script:lblJuEstado)
    [void]$t.Controls.Add($barra, 0, 2)

    $script:gridJuegos = New-Grilla
    $cIcono = New-Object System.Windows.Forms.DataGridViewImageColumn
    $cIcono.Name = 'IconoJuego'
    $cIcono.HeaderText = ''
    $cIcono.Width = 52
    $cIcono.ImageLayout = [System.Windows.Forms.DataGridViewImageCellLayout]::Zoom
    $cIcono.DefaultCellStyle.NullValue = $null
    $cIcono.DefaultCellStyle.Padding = New-Object System.Windows.Forms.Padding(6, 8, 6, 8)
    [void]$script:gridJuegos.Columns.Add($cIcono)
    [void]$script:gridJuegos.Columns.Add((Add-Col 'Juego' 'Juego' 240 'text' $mIzq))
    [void]$script:gridJuegos.Columns.Add((Add-Col 'Launcher' 'Tienda' 96 'text' $mIzq))
    [void]$script:gridJuegos.Columns.Add((Add-Col 'Carpeta' 'Carpeta' 300 'text' $mIzq))
    [void]$script:gridJuegos.Columns.Add((Add-Col 'Tamano' 'Tamaño' 84 'text' $mDer))
    $cCarpeta = New-Object System.Windows.Forms.DataGridViewButtonColumn
    $cCarpeta.Name = 'BtnCarpeta'
    $cCarpeta.HeaderText = ''
    $cCarpeta.Text = (T 'Carpeta')
    $cCarpeta.UseColumnTextForButtonValue = $true
    $cCarpeta.Width = 88
    $cCarpeta.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $cCarpeta.DefaultCellStyle.BackColor = $C_CAMPO
    $cCarpeta.DefaultCellStyle.ForeColor = $C_TEXTO
    $cCarpeta.DefaultCellStyle.SelectionBackColor = $C_CAMPO
    [void]$script:gridJuegos.Columns.Add($cCarpeta)
    $cAbrir = New-Object System.Windows.Forms.DataGridViewButtonColumn
    $cAbrir.Name = 'BtnAbrir'
    $cAbrir.HeaderText = ''
    $cAbrir.Text = (T 'Abrir')
    $cAbrir.UseColumnTextForButtonValue = $true
    $cAbrir.Width = 76
    $cAbrir.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $cAbrir.DefaultCellStyle.BackColor = $C_CAMPO
    $cAbrir.DefaultCellStyle.ForeColor = $C_TEXTO
    $cAbrir.DefaultCellStyle.SelectionBackColor = $C_CAMPO
    [void]$script:gridJuegos.Columns.Add($cAbrir)
    Add-BotonColumna $script:gridJuegos 'BtnCarpeta'
    Add-BotonColumna $script:gridJuegos 'BtnAbrir'
    Add-HoverFila $script:gridJuegos
    $script:gridJuegos.Columns['Carpeta'].AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
    $script:gridJuegos.add_CellContentClick({
        param($origen, $evento)
        try {
            $fila = $script:gridJuegos.Rows[$evento.RowIndex]
            if ($null -eq $fila) { return }
            $j = $fila.Tag
            if ($null -eq $j) { return }
            $col = $script:gridJuegos.Columns[$evento.ColumnIndex].Name
            if ($col -eq 'BtnCarpeta') { Abrir-Carpeta ([string]$j.Carpeta) ([string]$j.Exe) }
            elseif ($col -eq 'BtnAbrir') { Abrir-Juego $j }
        } catch { }
    })
    Add-GrillaConBarra $t $script:gridJuegos 0 3 34

    $v.Controls.Add($t)
    return $v
}


# ---------------------------------------------------------------------
#  Animaciones dibujadas a mano (sin imagenes ni librerias extra).
# ---------------------------------------------------------------------
$script:picDelfines = $null
$script:BmpDelfines = $null
$script:PasoDelfines = 0
$script:BuscarDriversActivo = $false
$script:picPescador = $null
$script:BmpPescador = $null
$script:PasoPescador = 0
$script:PescaActiva = $false
$script:PezTotal = 0
$script:PezHechos = 0
$script:PezFase = 0.0
$script:PezTotalTexto = ''
$script:PezNombres = @()
$script:PezPaso = 0.045
$script:RelojAnim = $null
$script:picBallenas = $null
$script:BmpBallenas = $null
$script:PasoBallenas = 0
$script:PasoHome = 0
$script:MemActiva = $false
$script:Bocados = New-Object System.Collections.ArrayList
$script:BocaX = [float]0
$script:BocaY = [float]0

function Dibujar-Bocado {
    param($g, [float]$x, [float]$y, [double]$escala, [int]$alfa)
    $cuerpo = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb($alfa, 178, 210, 238))
    $g.FillEllipse($cuerpo, [float]($x - (18 * $escala)), $y, [float](18 * $escala), [float](9 * $escala))
    $cola = New-Object System.Drawing.Drawing2D.GraphicsPath
    $cola.AddPolygon([System.Drawing.PointF[]]@(
        (New-Object System.Drawing.PointF([float]($x - 1), [float]($y + (4.5 * $escala)))),
        (New-Object System.Drawing.PointF([float]($x + (7 * $escala)), [float]($y - (1 * $escala)))),
        (New-Object System.Drawing.PointF([float]($x + (7 * $escala)), [float]($y + (10 * $escala))))))
    $g.FillPath($cuerpo, $cola)
    $cola.Dispose()
    $cuerpo.Dispose()
}

function Dibujar-Bocados {
    param($g, [int]$ancho, [int]$alto, [int]$yAgua, [int]$paso)
    if ($null -eq $script:Bocados) { return }
    if ($script:Bocados.Count -le 0) { return }
    $bocaX = [float]$script:BocaX
    $bocaY = [float]$script:BocaY
    $base = [float]($yAgua - 6)
    $hechos = @()
    foreach ($b in $script:Bocados) {
        $dur = [double]($b.Fin - $b.Inicio)
        if ($dur -le 0) { $dur = 1 }
        $t = ([double]$paso - [double]$b.Inicio) / $dur
        if ($t -ge 1) { $hechos = $hechos + $b; continue }
        if ($t -lt 0) { continue }
        $e = $t * $t * (3 - (2 * $t))
        $x = [float](($ancho + 30) - ((($ancho + 30) - $bocaX) * $e))
        $y = [float]($base + (($bocaY - $base) * $e) - ([Math]::Sin([Math]::PI * $e) * 14))
        $esc = [double](1 - (0.45 * $e))
        $alfa = [int](225 - (125 * $e))
        Dibujar-Bocado $g $x $y $esc $alfa
    }
    foreach ($b in $hechos) { [void]$script:Bocados.Remove($b) }
}

function Dibujar-Ola {
    param($g, [int]$ancho, [int]$y, [int]$paso, [double]$amplitud)
    $lapiz = New-Object System.Drawing.Pen($C_LINEA, 1.5)
    $pts = New-Object System.Collections.Generic.List[System.Drawing.PointF]
    $x = 0
    while ($x -le $ancho) {
        $v = [Math]::Sin(($x / 78.0) + ($paso * 0.12)) * $amplitud
        $v = $v + ([Math]::Sin(($x / 31.0) - ($paso * 0.07)) * ($amplitud * 0.35))
        $v = $v + ([Math]::Sin(($x / 152.0) + ($paso * 0.045)) * ($amplitud * 0.5))
        $pts.Add((New-Object System.Drawing.PointF([float]$x, [float]($y + $v))))
        $x = $x + 8
    }
    if ($pts.Count -gt 1) { $g.DrawLines($lapiz, $pts.ToArray()) }
    $lapiz.Dispose()
}

function Dibujar-CieloYAgua {
    param($g, [int]$ancho, [int]$alto, [int]$yAgua)
    $h1 = [Math]::Max(1, $yAgua)
    $rCielo = New-Object System.Drawing.Rectangle(0, 0, $ancho, $h1)
    $brC = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rCielo, [System.Drawing.Color]::FromArgb(5, 8, 15), [System.Drawing.Color]::FromArgb(16, 27, 46), [System.Drawing.Drawing2D.LinearGradientMode]::Vertical)
    $g.FillRectangle($brC, $rCielo)
    $brC.Dispose()
    $h2 = [Math]::Max(1, $alto - $yAgua)
    $rAgua = New-Object System.Drawing.Rectangle(0, $yAgua, $ancho, $h2)
    $brA = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rAgua, [System.Drawing.Color]::FromArgb(18, 46, 78), [System.Drawing.Color]::FromArgb(5, 11, 20), [System.Drawing.Drawing2D.LinearGradientMode]::Vertical)
    $g.FillRectangle($brA, $rAgua)
    $brA.Dispose()
}

function Dibujar-Burbujas {
    param($g, [int]$ancho, [int]$alto, [int]$yAgua, [int]$paso)
    $recorrido = [double]($alto - $yAgua)
    if ($recorrido -le 4) { return }
    $pincel = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(46, 150, 210, 240))
    for ($i = 0; $i -lt 4; $i++) {
        $base = ($i * 151) % [Math]::Max(1, $ancho)
        $x = [float]($base + ([Math]::Sin(($paso * 0.03) + $i) * 6))
        $subida = (($paso * (0.7 + ($i * 0.15)) + ($i * 41)) % $recorrido)
        $y = [float]($yAgua + $recorrido - $subida)
        $r = [float](1.5 + (($i % 3) * 1.2))
        $g.FillEllipse($pincel, $x, $y, $r, $r)
    }
    $pincel.Dispose()
}


function Dibujar-Delfines {
    param($g, [int]$ancho, [int]$alto, [int]$paso, [bool]$buscando)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $yAgua = [int]($alto * 0.86)
    Dibujar-CieloYAgua $g $ancho $alto $yAgua
    Dibujar-Burbujas $g $ancho $alto $yAgua $paso
    Dibujar-Ola $g $ancho $yAgua $paso 5.0
    $peces = @(
        @(0.03, 0.30, 1.00, 0), @(0.09, 0.62, 0.85, 0), @(0.15, 0.20, 1.15, 0),
        @(0.21, 0.46, 0.95, 0), @(0.27, 0.10, 0.80, 0), @(0.33, 0.38, 1.05, 0),
        @(0.39, 0.58, 0.90, 0), @(0.45, 0.22, 1.10, 0), @(0.51, 0.44, 0.85, 0),
        @(0.57, 0.14, 1.00, 0), @(0.63, 0.52, 0.95, 0), @(0.69, 0.28, 0.80, 0),
        @(0.75, 0.46, 1.05, 0), @(0.81, 0.18, 0.90, 0), @(0.87, 0.40, 0.85, 0),
        @(0.93, 0.60, 1.00, 0), @(0.99, 0.26, 0.80, 0),
        @(0.18, 0.70, 0.78, 0), @(0.36, 0.76, 0.72, 0), @(0.54, 0.72, 0.76, 0),
        @(0.72, 0.78, 0.70, 0), @(0.90, 0.74, 0.75, 0),
        @(0.06, 0.30, 0.95, 1), @(0.24, 0.55, 0.85, 1), @(0.48, 0.35, 1.00, 1),
        @(0.66, 0.60, 0.80, 1), @(0.84, 0.30, 0.90, 1))
    $ind = 0
    foreach ($p in $peces) {
        $fx = [double]$p[0]
        $fy = [double]$p[1]
        $fe = [double]$p[2]
        $deriva = [Math]::Sin(($paso * 0.03) + ($ind * 1.3)) * 9
        $px = [float](($ancho * $fx) + $deriva + ($paso * 0.4))
        $px = [float]((($px + 70) % ($ancho + 140)) - 70)
        $deb = 0
        try { $deb = [int]$p[3] } catch { $deb = 0 }
        if ($deb -eq 1) {
            $py = [float]($yAgua + 12 + ($fy * 36) + ([Math]::Sin(($paso * 0.05) + ($ind * 0.9)) * 4))
        } else {
            $py = [float]($yAgua - 12 - ($fy * 62) + ([Math]::Sin(($paso * 0.05) + ($ind * 0.9)) * 5))
        }
        $giro = [double]([Math]::Sin(($paso * 0.05) + ($ind * 0.9)) * 7)
        Dibujar-PezChico $g $px $py ($fe * 1.1) $giro $paso ($ind % 2)
        $ind = $ind + 1
    }
    $cuantos = 1
    $multi = 1.0
    if ($buscando) { $cuantos = 5; $multi = 3.6 }
    for ($i = 0; $i -lt $cuantos; $i++) {
        $vel = (2.1 + ($i * 0.35)) * $multi
        $recorrido = $ancho + 260
        $base = ($paso * $vel) + ($i * 210)
        $x = [float](($base % $recorrido) - 130)
        $salto = [Math]::Sin(($paso * 0.16 * $multi) + ($i * 1.7))
        $y = [float]($yAgua - 30 - ($salto * 16))
        $giro = [double]($salto * 12)
        Dibujar-Delfin $g $x ($y + ([Math]::Sin(($paso * 0.06) + ($i * 1.7)) * 4)) 0.85 $giro
    }
    if ($buscando) {
        $fuente = New-Object System.Drawing.Font('Segoe UI', 9)
        $pincel = New-Object System.Drawing.SolidBrush($C_TEXTO2)
        $puntos = ('.' * (1 + ($paso % 3)))
        $g.DrawString(('Buscando drivers' + $puntos), $fuente, $pincel, [float]18, [float]12)
        $pincel.Dispose()
        $fuente.Dispose()
    }
}

# ---------------------------------------------------------------------
#  BALLENA Y DELFINES
#  Dibujos con forma propia: cabeza grande, linea de la boca y aleta
#  horizontal en la ballena; hocico, aleta dorsal curva y cola en dos
#  puntas en los delfines, que nadan con un cardumen de peces chicos.
# ---------------------------------------------------------------------
# --- piezas para dibujar las mascotas ---
function Color-Mascota {
    param([string]$hex)
    if ($hex.Length -eq 6) { $hex = 'FF' + $hex }
    return [System.Drawing.Color]::FromArgb([Convert]::ToInt32($hex.Substring(0, 2), 16), [Convert]::ToInt32($hex.Substring(2, 2), 16), [Convert]::ToInt32($hex.Substring(4, 2), 16), [Convert]::ToInt32($hex.Substring(6, 2), 16))
}
function Puntos-Mascota {
    param($v)
    $pts = New-Object 'System.Drawing.PointF[]' ([int]($v.Count / 2))
    for ($i = 0; $i -lt $pts.Length; $i++) { $pts[$i] = New-Object System.Drawing.PointF([float]$v[2 * $i], [float]$v[(2 * $i) + 1]) }
    return , $pts
}
function Ovalo {
    param($g, [string]$color, [float]$x, [float]$y, [float]$w, [float]$h)
    $br = New-Object System.Drawing.SolidBrush((Color-Mascota $color))
    $g.FillEllipse($br, $x, $y, $w, $h)
    $br.Dispose()
}
function Curva {
    param($g, [string]$color, $v)
    $br = New-Object System.Drawing.SolidBrush((Color-Mascota $color))
    $g.FillClosedCurve($br, (Puntos-Mascota $v))
    $br.Dispose()
}
function Trazo {
    param($g, [string]$color, [float]$grosor, $v)
    $pl = New-Object System.Drawing.Pen((Color-Mascota $color), $grosor)
    $pl.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
    $pl.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
    $pl.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
    $g.DrawCurve($pl, (Puntos-Mascota $v))
    $pl.Dispose()
}

function Dibujar-Tripulacion {
    param($g, [float]$x, [float]$y, [double]$escala, [int]$paso, [bool]$trabajando, [double]$tirar)
    $estado = $g.Save()
    $g.TranslateTransform($x, $y)
    $g.ScaleTransform($escala, $escala)
    $cierra = (($paso % 50) -lt 3)
    # cana e hilo
    Trazo $g 'D9B27C' 2.5 @(8, -28, 40, -56, 70, -70)
    Trazo $g 'C8D8EE' 1 @(70, -70, 70, (-4 + $tirar))
    # capa amarilla
    Curva $g '8A5A12' @(-20, -6, -18, -30, -6, -40, 8, -30, 12, -6)
    Curva $g 'FFD24A' @(-18, -7, -16, -29, -6, -38, 6, -29, 10, -7)
    Ovalo $g 'B87A18' -6 -24 4 4
    Ovalo $g 'B87A18' -6 -15 4 4
    # cabeza grande
    Ovalo $g '8A5A3C' -23 -68 36 34
    Ovalo $g 'FFD9B8' -21 -66 32 30
    if ($cierra -or $trabajando) {
        Trazo $g '2B1B14' 2 @(-14, -50, -10, -54, -6, -50)
        Trazo $g '2B1B14' 2 @(0, -50, 4, -54, 8, -50)
    } else {
        Ovalo $g '2B1B14' -13 -56 7 9
        Ovalo $g '2B1B14' 0 -56 7 9
        Ovalo $g 'FFFFFF' -10 -54 3 3
        Ovalo $g 'FFFFFF' 3 -54 3 3
    }
    Ovalo $g '90FF7A7A' -20 -48 8 5
    Ovalo $g '90FF7A7A' 4 -48 8 5
    if ($trabajando) { Ovalo $g '8C2F3F' -7 -46 9 8 }
    else { Trazo $g '8C2F3F' 1.8 @(-8, -44, -3, -41, 2, -44) }
    # gorro de marinero
    Curva $g '8A5A12' @(-25, -60, -16, -78, -4, -82, 9, -76, 16, -60, -4, -64)
    Curva $g 'FFC52E' @(-22, -61, -15, -76, -4, -80, 8, -74, 13, -61, -4, -66)
    Ovalo $g 'FFE38A' -12 -76 9 5
    # mano
    Ovalo $g 'FFD9B8' 4 -31 9 9
    # gato ayudante
    $rabo = [Math]::Sin($paso * 0.16) * 7
    Trazo $g 'E88B3C' 5 @(-42, -8, -52, -12, (-52 + $rabo), -28)
    Ovalo $g 'F4A04C' -45 -22 19 18
    Curva $g 'F4A04C' @(-47, -32, -46, -46, -37, -37)
    Curva $g 'F4A04C' @(-32, -37, -23, -46, -22, -32)
    Ovalo $g 'F4A04C' -47 -41 25 22
    Ovalo $g 'FFF1DE' -41 -29 13 9
    if ($cierra) {
        Trazo $g '2B1B14' 1.5 @(-42, -32, -39, -34, -37, -32)
        Trazo $g '2B1B14' 1.5 @(-32, -32, -30, -34, -27, -32)
    } else {
        Ovalo $g '2B1B14' -42 -35 5 6
        Ovalo $g '2B1B14' -32 -35 5 6
        Ovalo $g 'FFFFFF' -40 -34 2 2
        Ovalo $g 'FFFFFF' -30 -34 2 2
    }
    Ovalo $g 'E0606E' -36 -28 3 2
    # bote
    Curva $g '5A3420' @(-64, -12, -30, -9, 30, -9, 64, -12, 46, 14, 0, 19, -46, 14)
    Curva $g 'B8743F' @(-60, -10, -30, -7, 30, -7, 60, -10, 43, 12, 0, 16, -43, 12)
    Trazo $g 'E8574E' 4 @(-52, 0, 0, 3, 52, 0)
    Ovalo $g 'FFF4DC' 20 4 7 7
    Ovalo $g 'FFF4DC' 33 3 7 7
    $g.Restore($estado)
}

function Dibujar-Ballena {
    param($g, [float]$x, [float]$y, [double]$escala, [double]$giro, [int]$paso = 0, [bool]$comiendo = $false)
    $estado = $g.Save()
    $g.TranslateTransform($x, $y)
    $g.RotateTransform($giro)
    $g.ScaleTransform($escala, $escala)
    $cola = [Math]::Sin($paso * 0.14) * 6
    $aleta = [Math]::Sin($paso * 0.19) * 5
    # cola con dos aletas redondas
    Curva $g '24466E' @(30, 24, 8, 14, -6, (-8 + $cola), -16, (-4 + $cola), -6, (8 + $cola), -20, (10 + $cola), -14, (20 + $cola), 6, 26, 28, 36)
    Curva $g '5B93DE' @(30, 25, 9, 16, -5, (-5 + $cola), -13, (-3 + $cola), -3, (10 + $cola), -17, (12 + $cola), -12, (18 + $cola), 7, 24, 28, 34)
    # cuerpo regordete con borde
    Curva $g '24466E' @(20, 14, 42, -12, 76, -18, 108, -6, 123, 18, 112, 42, 78, 54, 44, 50, 22, 36)
    Curva $g '5B93DE' @(22, 15, 43, -10, 76, -16, 106, -5, 121, 18, 110, 40, 78, 52, 45, 48, 24, 35)
    Curva $g 'E3F1FF' @(36, 36, 62, 33, 92, 30, 118, 25, 108, 41, 78, 51, 48, 47)
    Trazo $g 'A9CBEF' 1.5 @(54, 41, 76, 44, 102, 39)
    Trazo $g 'A9CBEF' 1.5 @(60, 46, 78, 48, 94, 45)
    Ovalo $g '60FFFFFF' 46 -9 26 10
    # ojos grandes que parpadean
    if (($paso % 45) -lt 3) {
        Trazo $g '14263F' 2.4 @(72, 10, 79, 14, 86, 10)
        Trazo $g '14263F' 2.4 @(97, 10, 103, 14, 109, 10)
    } else {
        Ovalo $g 'FFFFFF' 70 -1 18 21
        Ovalo $g 'FFFFFF' 96 -1 15 20
        Ovalo $g '14263F' 75 3 12 15
        Ovalo $g '14263F' 99 3 11 15
        Ovalo $g 'FFFFFF' 80 5 5 5
        Ovalo $g 'FFFFFF' 103 5 5 5
        Ovalo $g 'FFFFFF' 77 13 3 3
        Ovalo $g 'FFFFFF' 101 13 3 3
    }
    # mejillas
    Ovalo $g '90FF8FA8' 62 19 12 7
    Ovalo $g '90FF8FA8' 108 18 11 7
    # boca
    if ($comiendo) {
        $abre = 9 + ([Math]::Abs([Math]::Sin($paso * 0.45)) * 7)
        Ovalo $g '6B2440' 86 22 20 $abre
        Ovalo $g 'FF7D9C' 90 (17 + $abre) 12 5
    } else {
        Trazo $g '14263F' 2.2 @(84, 23, 93, 29, 104, 23)
    }
    # aleta que saluda
    Curva $g '24466E' @(58, 30, 46, (42 + $aleta), 38, (54 + $aleta), 52, (54 + $aleta), 70, 38)
    Curva $g '4A80CC' @(59, 31, 48, (43 + $aleta), 41, (52 + $aleta), 52, (52 + $aleta), 68, 37)
    # chorro de agua con gotitas
    $soplo = [Math]::Sin($paso * 0.09)
    if ($soplo -gt 0.1) {
        $h = $soplo * 16
        Trazo $g 'BFE6FF' 3 @(66, -17, 66, (-24 - $h))
        Trazo $g 'BFE6FF' 2.5 @(66, (-23 - $h), 58, (-30 - $h), 52, (-23 - $h))
        Trazo $g 'BFE6FF' 2.5 @(66, (-23 - $h), 74, (-30 - $h), 80, (-23 - $h))
        Ovalo $g 'BFE6FF' 48 (-20 - $h) 6 8
        Ovalo $g 'BFE6FF' 79 (-20 - $h) 6 8
    }
    $g.Restore($estado)
}

function Dibujar-Delfin {
    param($g, [float]$x, [float]$y, [double]$escala, [double]$giro)
    $estado = $g.Save()
    $g.TranslateTransform($x, $y)
    $g.RotateTransform($giro)
    $g.ScaleTransform($escala, $escala)
    Curva $g '235A73' @(18, 28, -2, 12, -14, 8, -6, 28, -16, 48, 0, 44, 18, 36)
    Curva $g '62C3DC' @(19, 29, -1, 15, -10, 12, -3, 29, -11, 43, 0, 41, 18, 35)
    Curva $g '235A73' @(40, 14, 44, -10, 56, -20, 58, -6, 68, 8)
    Curva $g '62C3DC' @(42, 14, 46, -8, 54, -16, 55, -4, 66, 10)
    Curva $g '235A73' @(8, 30, 34, 8, 64, 1, 90, 6, 104, 18, 122, 22, 124, 29, 104, 32, 80, 43, 44, 44)
    Curva $g '62C3DC' @(10, 30, 35, 10, 64, 3, 89, 8, 103, 20, 120, 23, 122, 27, 102, 30, 79, 41, 45, 42)
    Curva $g 'E6FAFF' @(26, 36, 58, 31, 98, 27, 120, 27, 102, 31, 78, 41, 46, 41)
    Trazo $g '235A73' 1.8 @(102, 27, 110, 29, 120, 26)
    Ovalo $g 'FFFFFF' 79 9 15 17
    Ovalo $g '14263F' 83 12 10 13
    Ovalo $g 'FFFFFF' 87 14 4 4
    Ovalo $g 'FFFFFF' 84 20 2 2
    Ovalo $g '90FF8FA8' 90 24 10 6
    Curva $g '3E9DBA' @(62, 34, 54, 48, 48, 52, 64, 48, 74, 36)
    $g.Restore($estado)
}

function Dibujar-PezChico {
    param($g, [float]$x, [float]$y, [double]$escala, [double]$giro, [int]$paso, [int]$tono = 0)
    $estado = $g.Save()
    $g.TranslateTransform($x, $y)
    $g.RotateTransform($giro)
    $g.ScaleTransform($escala, $escala)
    $m = [Math]::Sin(($paso * 0.3) + $x) * 2
    $color = 'FFB347'
    if ($tono -ne 0) { $color = 'FF7F8E' }
    Curva $g $color @(-5, 0, -13, (-6 + $m), -10, 0, -13, (6 + $m))
    Ovalo $g $color -8 -6 17 12
    Ovalo $g '70FFFFFF' -3 -5 7 3
    Ovalo $g 'FFFFFF' 2 -4 5 5
    Ovalo $g '14263F' 4 -3 3 3
    $g.Restore($estado)
}

function Dibujar-Pescador {
    param($g, [int]$ancho, [int]$alto, [int]$paso, [bool]$trabajando)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $yAgua = [int]($alto * 0.62)
    Dibujar-CieloYAgua $g $ancho $alto $yAgua
    Dibujar-Burbujas $g $ancho $alto $yAgua $paso
    Dibujar-Ola $g $ancho $yAgua $paso 4.0
    $xBote = [int]($ancho * 0.48)
    $esc = [Math]::Min(1.5, $ancho / 175.0)
    $yBote = $yAgua + ([Math]::Sin($paso * 0.07) * 3)
    $tirar = [Math]::Sin($paso * 0.12) * 6
    if ($trabajando) { $tirar = [Math]::Sin($paso * 0.5) * 9 }
    Dibujar-Tripulacion $g $xBote $yBote $esc $paso $trabajando $tirar
    $puntaCana = [float]($xBote + (70 * $esc))
    $finHilo = [float]($yBote + ((-4 + $tirar) * $esc))
    if ($script:PezTotal -gt 0) {
        $fase = [double]$script:PezFase
        if ($fase -lt 0 -or $fase -gt 1) { $fase = 0 }
        $fase = $fase * $fase * (3 - (2 * $fase))
        $px = [float]($puntaCana - (($puntaCana - ($xBote + (26 * $esc))) * $fase))
        $py = [float]($finHilo - (($finHilo - ($yBote - (52 * $esc))) * $fase))
        $wig = [Math]::Sin(($paso * 0.6)) * 3
        Dibujar-PezChico $g ($px + 10) ($py + 5 + $wig) 1.4 0.0 $paso 0
        $nombrePez = ''
        $listaNombres = @($script:PezNombres)
        if ($script:PezHechos -lt $listaNombres.Count) { $nombrePez = [string]$listaNombres[$script:PezHechos] }
        if (-not [string]::IsNullOrWhiteSpace($nombrePez)) {
            if ($nombrePez.Length -gt 34) { $nombrePez = $nombrePez.Substring(0, 31) + '...' }
            $fuentePez = New-Object System.Drawing.Font('Segoe UI', 8)
            $pincelPez = New-Object System.Drawing.SolidBrush($C_BLANCO)
            $g.DrawString($nombrePez, $fuentePez, $pincelPez, [float]($px + 26), [float]($py - 3))
            $pincelPez.Dispose()
            $fuentePez.Dispose()
        }
    } elseif ($trabajando) {
        Dibujar-PezChico $g $puntaCana $finHilo 0.9 -80.0 $paso 0
    }
    $fuente = New-Object System.Drawing.Font('Segoe UI', 9)
    $pincel = New-Object System.Drawing.SolidBrush($C_TEXTO2)
    if ($script:PezTotal -gt 0) {
        $txt = (TF 'Pescados: {0} de {1}' $script:PezHechos $script:PezTotal)
        $g.DrawString($txt, $fuente, $pincel, [float]18, [float]12)
    } elseif ($trabajando) {
        $txt = 'Limpiando' + ('.' * (1 + ($paso % 3)))
        $g.DrawString($txt, $fuente, $pincel, [float]18, [float]12)
    }
    $pincel.Dispose()
    $fuente.Dispose()
}


function Dibujar-Ballenas {
    param($g, [int]$ancho, [int]$alto, [int]$paso, [bool]$trabajando)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $yAgua = [int]($alto * 0.62)
    Dibujar-CieloYAgua $g $ancho $alto $yAgua
    Dibujar-Burbujas $g $ancho $alto $yAgua $paso
    Dibujar-Ola $g $ancho $yAgua $paso 6.0
    if (-not $trabajando) {
        $esc = [Math]::Min(1.7, $ancho / 180.0)
        $xc = [float](($ancho / 2) - (52 * $esc) + ([Math]::Sin($paso * 0.011) * ($ancho * 0.04)))
        $yc = [float]($yAgua - (42 * $esc) - ([Math]::Sin($paso * 0.028) * 7))
        $respira = 1 + ([Math]::Sin($paso * 0.07) * 0.022)
        $giro = [double]([Math]::Cos($paso * 0.011) * 4)
        $script:BocaX = [float]($xc + (96 * $esc))
        $script:BocaY = [float]($yc + (26 * $esc))
        $comiendo = ($null -ne $script:Bocados -and $script:Bocados.Count -gt 0)
        Dibujar-Ballena $g $xc $yc ($esc * $respira) $giro $paso $comiendo
        Dibujar-Bocados $g $ancho $alto $yAgua $paso
        return
    }
    $cuantas = 3
    for ($i = 0; $i -lt $cuantas; $i++) {
        $t = (($paso * 0.011) + ($i * 0.42)) % 1.0
        if ($t -lt 0.10 -or $t -gt 0.90) { continue }
        $x = [float](($ancho + 220) * $t - 110)
        $altura = [Math]::Sin([Math]::PI * $t) * ($alto * 0.36)
        $y = [float]($yAgua - 26 - $altura)
        $giro = [double]([Math]::Cos([Math]::PI * $t) * 32)
        Dibujar-Ballena $g $x $y 0.85 $giro $paso $true
    }
    $fuente = New-Object System.Drawing.Font('Segoe UI', 9)
    $pincel = New-Object System.Drawing.SolidBrush($C_TEXTO2)
    if ($trabajando) {
        $txt = 'Liberando memoria' + ('.' * (1 + ($paso % 3)))
        $g.DrawString($txt, $fuente, $pincel, [float]18, [float]12)
    }
    $pincel.Dispose()
    $fuente.Dispose()
}

function Pintar-Ballenas {
    if ($null -eq $script:picBallenas) { return }
    $ancho = [int]$script:picBallenas.Width
    $alto = [int]$script:picBallenas.Height
    if ($ancho -le 8 -or $alto -le 8) { return }
    if ($null -eq $script:BmpBallenas -or [int]$script:BmpBallenas.Width -ne $ancho -or [int]$script:BmpBallenas.Height -ne $alto) {
        if ($null -ne $script:BmpBallenas) { $script:BmpBallenas.Dispose() }
        $script:BmpBallenas = New-Object System.Drawing.Bitmap($ancho, $alto)
        $script:picBallenas.Image = $script:BmpBallenas
    }
    $script:PasoBallenas = $script:PasoBallenas + 1
    $g = [System.Drawing.Graphics]::FromImage($script:BmpBallenas)
    Dibujar-Ballenas $g $ancho $alto $script:PasoBallenas $script:MemActiva
    $g.Dispose()
    $script:picBallenas.Refresh()
}

function Nueva-Animacion {
    param([string]$Tipo)
    $pic = New-Object System.Windows.Forms.PictureBox
    $pic.Dock = [System.Windows.Forms.DockStyle]::Fill
    $pic.BackColor = $C_FONDO
    $pic.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Normal
    $pic.Tag = $Tipo
    try {
        $prop = $pic.GetType().GetProperty('DoubleBuffered', [System.Reflection.BindingFlags]'NonPublic,Instance')
        if ($null -ne $prop) { $prop.SetValue($pic, $true) }
    } catch { }
    $pic.add_Paint({
        param($origen, $evento)
        try {
            $g = $evento.Graphics
            if ($null -eq $g) { return }
            $t = [string]$origen.Tag
            $an = [int]$origen.Width
            $al = [int]$origen.Height
            if ($an -le 8 -or $al -le 8) { return }
            if ($t -eq 'delfines') { Dibujar-Delfines $g $an $al $script:PasoDelfines $script:BuscarDriversActivo }
            elseif ($t -eq 'pescador') { Dibujar-Pescador $g $an $al $script:PasoPescador $script:PescaActiva }
            elseif ($t -eq 'ballenas') { Dibujar-Ballenas $g $an $al $script:PasoBallenas $script:MemActiva }
            elseif ($t -eq 'home') { Dibujar-PescadorHome $g $an $al $script:PasoHome }
        } catch { }
    })
    return $pic
}

function Ubicar-En {
    param($Contenedor, $Boton, [string]$Modo = 'centro')
    $Contenedor.Tag = @{ Boton = $Boton; Modo = $Modo }
    $accion = {
        param($o, $e)
        try {
            $d = $o.Tag
            if ($null -eq $d) { return }
            $b = $d.Boton
            $x = [int](($o.Width - $b.Width) / 2)
            $y = [int](($o.Height - $b.Height) / 2)
            if ([string]$d.Modo -eq 'abajo') { $y = [int]($o.Height - $b.Height - 16) }
            if ($x -lt 0) { $x = 0 }
            if ($y -lt 0) { $y = 0 }
            $b.Location = New-Object System.Drawing.Point($x, $y)
        } catch { }
    }
    $Contenedor.add_Resize($accion)
    & $accion $Contenedor $null
}

function Avanzar-Pez {
    if ($script:PezTotal -le 0) { return }
    if ($script:PezHechos -ge $script:PezTotal) { return }
    $pasoPez = 0.045
    if ($script:PezPaso -gt 0) { $pasoPez = [double]$script:PezPaso }
    $script:PezFase = $script:PezFase + $pasoPez
    if ($script:PezFase -lt 1) { return }
    $script:PezFase = 0
    $script:PezHechos = $script:PezHechos + 1
    if ($script:PezHechos -ge $script:PezTotal) {
        $script:PezTotal = 0
        $script:PezFase = 0
        if ($null -ne $script:lblBoEstado) {
            $script:lblBoEstado.Text = $script:PezTotalTexto
            $script:lblBoEstado.ForeColor = $C_TEXTO
        }
    }
}

function Pintar-Animaciones {
    try {
        if ($null -ne $script:Barrido -and $script:Barrido.Visible) {
            $script:BarridoPaso = $script:BarridoPaso + 1
            $anchoBarrido = 0
            try { $anchoBarrido = [int]$script:Barrido.Parent.ClientSize.Width } catch { $anchoBarrido = 0 }
            $w = [int]($anchoBarrido * ($script:BarridoPaso / 6.0))
            if ($script:BarridoPaso -ge 6 -or $w -ge $anchoBarrido) {
                $script:Barrido.Visible = $false
            } else {
                $script:Barrido.Width = $w
            }
        }
        if ($script:VistaActual -eq 'home') {
            if ($null -ne $script:picHome) {
                $script:PasoHome = $script:PasoHome + 1
                $script:picHome.Invalidate()
            }
        } elseif ($script:VistaActual -eq 'update') {
            if ($null -ne $script:picDelfines) {
                $script:PasoDelfines = $script:PasoDelfines + 1
                $script:picDelfines.Invalidate()
            }
        } elseif ($script:VistaActual -eq 'boost') {
            if ($null -ne $script:picPescador) {
                $script:PasoPescador = $script:PasoPescador + 1
                $script:PasoHome = $script:PasoHome + 1
                Avanzar-Pez
                $script:picPescador.Invalidate()
            }
            if ($null -ne $script:picBallenas) {
                $script:PasoBallenas = $script:PasoBallenas + 1
                $script:picBallenas.Invalidate()
            }
        }
    } catch { }
}

$script:RelojRefresco = $null

function Refrescar-Mediciones {
    try {
        if ($null -ne $script:lblRam) { Actualizar-Ram }
    } catch { }
}

function Iniciar-RefrescoAuto {
    try {
        $seg = 0
        try { $seg = [int]$script:RefrescoApp } catch { $seg = 0 }
        if ($seg -le 0) {
            if ($null -ne $script:RelojRefresco) { $script:RelojRefresco.Stop() }
            return
        }
        if ($null -eq $script:RelojRefresco) {
            $script:RelojRefresco = New-Object System.Windows.Forms.Timer
            $script:RelojRefresco.add_Tick({ Refrescar-Mediciones })
        }
        $script:RelojRefresco.Interval = ($seg * 1000)
        $script:RelojRefresco.Start()
    } catch { }
}

$script:TrayAviso = $null

function Avisar-Fin {
    param([string]$Texto)
    try {
        if (-not $script:AvisoApp) { return }
        if ([string]::IsNullOrWhiteSpace($Texto)) { return }
        if ($null -eq $script:TrayAviso) {
            $script:TrayAviso = New-Object System.Windows.Forms.NotifyIcon
            if ($null -ne $script:IconoGrande) { $script:TrayAviso.Icon = $script:IconoGrande }
            else { $script:TrayAviso.Icon = [System.Drawing.SystemIcons]::Application }
            $script:TrayAviso.Text = 'Marea'
            $script:TrayAviso.Visible = $true
        }
        $script:TrayAviso.BalloonTipTitle = 'Marea'
        $script:TrayAviso.BalloonTipText = $Texto
        $script:TrayAviso.BalloonTipIcon = [System.Windows.Forms.ToolTipIcon]::Info
        $script:TrayAviso.ShowBalloonTip(6000)
        $t = New-Object System.Windows.Forms.Timer
        $t.Interval = 9000
        $t.add_Tick({
            try { $t.Stop(); $t.Dispose() } catch { }
            try { if ($null -ne $script:TrayAviso) { $script:TrayAviso.Visible = $false } } catch { }
        })
        $t.Start()
    } catch { }
}

function Iniciar-Animaciones {
    if (-not $script:Animaciones) {
        try { Pintar-Animaciones } catch { }
        return
    }
    try {
        if ($null -eq $script:RelojAnim) {
            $script:RelojAnim = New-Object System.Windows.Forms.Timer
            $script:RelojAnim.Interval = 60
            $script:RelojAnim.add_Tick({ Pintar-Animaciones })
        }
        if (-not $script:RelojAnim.Enabled) { $script:RelojAnim.Start() }
    } catch { }
    Pintar-Animaciones
}

# ---------------------------------------------------------------------
#  Icono propio en la barra de tareas y barra de titulo oscura.
# ---------------------------------------------------------------------
try {
    Add-Type -Namespace Marea -Name Nativa -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("shell32.dll", SetLastError = true, CharSet = System.Runtime.InteropServices.CharSet.Unicode)]
public static extern int SetCurrentProcessExplicitAppUserModelID(string AppID);
[System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Auto)]
public static extern System.IntPtr SendMessage(System.IntPtr hWnd, int Msg, System.IntPtr wParam, System.IntPtr lParam);
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern bool ReleaseCapture();
[System.Runtime.InteropServices.DllImport("dwmapi.dll", PreserveSig = true)]
public static extern int DwmSetWindowAttribute(System.IntPtr hwnd, int attr, ref int attrValue, int attrSize);
[System.Runtime.InteropServices.DllImport("ntdll.dll")]
public static extern int NtSetSystemInformation(int InfoClass, System.IntPtr Info, int Length);
[System.Runtime.InteropServices.DllImport("psapi.dll", SetLastError = true)]
public static extern bool EmptyWorkingSet(System.IntPtr hProcess);
'@
} catch { }

# Identidad propia: sin esto Windows usa el icono de powershell.exe en la barra de tareas.
try { [void][Marea.Nativa]::SetCurrentProcessExplicitAppUserModelID('Marea.App') } catch { }

$script:IconoGrande = $null
$script:IconoChico = $null
if (-not [string]::IsNullOrWhiteSpace($script:RutaIcono)) {
    # Tamanos grandes: Windows los achica con nitidez en pantallas con zoom.
    try { $script:IconoGrande = New-Object System.Drawing.Icon($script:RutaIcono, (New-Object System.Drawing.Size(64, 64))) } catch { }
    try { $script:IconoChico = New-Object System.Drawing.Icon($script:RutaIcono, (New-Object System.Drawing.Size(32, 32))) } catch { }
} elseif ($script:SoyExe) {
    # Compilado como .exe: el icono va adentro del programa.
    try {
        $ic = [System.Drawing.Icon]::ExtractAssociatedIcon([string]$script:RutaPs1)
        if ($null -ne $ic) {
            $script:IconoGrande = $ic
            $script:IconoChico = $ic
        }
    } catch { }
}

$script:BarraPropia = $false

function Aplicar-IconoVentana {
    param([switch]$SoloMensaje)
    try {
        if ($null -ne $script:IconoGrande) {
            if (-not $SoloMensaje) { $form.Icon = $script:IconoGrande }
            [void][Marea.Nativa]::SendMessage($form.Handle, 0x0080, [IntPtr]1, $script:IconoGrande.Handle)
        }
        if ($null -ne $script:IconoChico) {
            [void][Marea.Nativa]::SendMessage($form.Handle, 0x0080, [IntPtr]0, $script:IconoChico.Handle)
        }
    } catch { }
}

function Get-ColorRef {
    param($Color)
    return (($Color.B * 65536) + ($Color.G * 256) + $Color.R)
}

function Aplicar-BarraOscura {
    $listo = $false
    try {
        if ($form.Handle -eq [IntPtr]::Zero) { return $false }
        $hwnd = $form.Handle
        foreach ($attr in @(20, 19)) {
            $uno = 1
            $r = [Marea.Nativa]::DwmSetWindowAttribute($hwnd, $attr, [ref]$uno, 4)
            if ($r -eq 0) { $listo = $true }
        }
        $fondo = Get-ColorRef $C_FONDO
        $texto = Get-ColorRef $C_TEXTO
        $borde = Get-ColorRef $C_LINEA
        $r35 = [Marea.Nativa]::DwmSetWindowAttribute($hwnd, 35, [ref]$fondo, 4)
        [void][Marea.Nativa]::DwmSetWindowAttribute($hwnd, 36, [ref]$texto, 4)
        [void][Marea.Nativa]::DwmSetWindowAttribute($hwnd, 34, [ref]$borde, 4)
        if ($r35 -eq 0) { $listo = $true }
    } catch { }
    return $listo
}

function Aplicar-BarraPropia {
    if ($script:BarraPropia) { return }
    try {
        $barra = New-Object System.Windows.Forms.Panel
        $barra.Dock = [System.Windows.Forms.DockStyle]::Top
        $barra.Height = 36
        $barra.BackColor = $C_FONDO

        if ($null -ne $script:IconoChico) {
            $pic = New-Object System.Windows.Forms.PictureBox
            $pic.Size = New-Object System.Drawing.Size(16, 16)
            $pic.Location = New-Object System.Drawing.Point(14, 10)
            $pic.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::StretchImage
            $pic.Image = $script:IconoChico.ToBitmap()
            $barra.Controls.Add($pic)
        }

        $lbl = New-Object System.Windows.Forms.Label
        $lbl.Text = (T 'Marea')
        $lbl.AutoSize = $true
        $lbl.Location = New-Object System.Drawing.Point(38, 10)
        $lbl.ForeColor = $C_TEXTO
        $lbl.BackColor = $C_FONDO
        $barra.Controls.Add($lbl)

        $btnCerrar = New-Object System.Windows.Forms.Button
        $btnCerrar.Text = [string][char]0x2715
        $btnCerrar.Size = New-Object System.Drawing.Size(48, 36)
        $btnCerrar.Location = New-Object System.Drawing.Point(($form.ClientSize.Width - 48), 0)
        $btnCerrar.Anchor = ([System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right)
        $btnCerrar.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $btnCerrar.FlatAppearance.BorderSize = 0
        $btnCerrar.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(150, 40, 46)
        $btnCerrar.BackColor = $C_FONDO
        $btnCerrar.ForeColor = $C_TEXTO
        $btnCerrar.TabStop = $false
        $btnCerrar.add_Click({ try { $form.Close() } catch { } })
        $barra.Controls.Add($btnCerrar)

        $btnMin = New-Object System.Windows.Forms.Button
        $btnMin.Text = [string][char]0x2013
        $btnMin.Size = New-Object System.Drawing.Size(48, 36)
        $btnMin.Location = New-Object System.Drawing.Point(($form.ClientSize.Width - 96), 0)
        $btnMin.Anchor = ([System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right)
        $btnMin.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $btnMin.FlatAppearance.BorderSize = 0
        $btnMin.FlatAppearance.MouseOverBackColor = $C_SEL
        $btnMin.BackColor = $C_FONDO
        $btnMin.ForeColor = $C_TEXTO
        $btnMin.TabStop = $false
        $btnMin.add_Click({ try { $form.WindowState = [System.Windows.Forms.FormWindowState]::Minimized } catch { } })
        $barra.Controls.Add($btnMin)

        $arrastrar = {
            param($origen, $evento)
            try {
                if ($evento.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
                    [void][Marea.Nativa]::ReleaseCapture()
                    [void][Marea.Nativa]::SendMessage($form.Handle, 0x00A1, [IntPtr]2, [IntPtr]0)
                }
            } catch { }
        }
        $barra.add_MouseDown($arrastrar)
        $lbl.add_MouseDown($arrastrar)

        $form.Controls.Add($barra)
        $form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
        $form.Padding = New-Object System.Windows.Forms.Padding(6, 0, 6, 6)
        $script:BarraPropia = $true

        $form.add_MouseDown({
            param($origen, $evento)
            try {
                if ($evento.Button -ne [System.Windows.Forms.MouseButtons]::Left) { return }
                $p = $form.PointToClient([System.Windows.Forms.Cursor]::Position)
                $b = 6
                $ht = 0
                if ($p.Y -le $b) { $ht = 12 }
                elseif ($p.Y -ge ($form.ClientSize.Height - $b)) { $ht = 15 }
                if ($p.X -le $b) {
                    if ($ht -eq 12) { $ht = 13 } elseif ($ht -eq 15) { $ht = 16 } else { $ht = 10 }
                } elseif ($p.X -ge ($form.ClientSize.Width - $b)) {
                    if ($ht -eq 12) { $ht = 14 } elseif ($ht -eq 15) { $ht = 17 } else { $ht = 11 }
                }
                if ($ht -ne 0) {
                    [void][Marea.Nativa]::ReleaseCapture()
                    [void][Marea.Nativa]::SendMessage($form.Handle, 0x00A1, [IntPtr]$ht, [IntPtr]0)
                }
            } catch { }
        })
    } catch { }
}

function Aplicar-BarraTitulo {
    if ($script:BarraPropia) { return }
    if (Aplicar-BarraOscura) { return }
    Aplicar-BarraPropia
}

$form = New-Object System.Windows.Forms.Form
$form.Text = (T 'Marea - Optimizador de PC')
$form.Size = New-Object System.Drawing.Size(1180, 700)
if ($script:VentanaApp -eq 'grande') { $form.Size = New-Object System.Drawing.Size(1420, 840) }
elseif ($script:VentanaApp -eq 'maximizada') { $form.WindowState = [System.Windows.Forms.FormWindowState]::Maximized }
$form.MinimumSize = New-Object System.Drawing.Size(1040, 620)
$form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
$form.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
if ($null -ne $script:IconoGrande) {
    try { $form.Icon = $script:IconoGrande } catch { }
}

$tabla = New-Object System.Windows.Forms.TableLayoutPanel
$tabla.Dock = [System.Windows.Forms.DockStyle]::Fill
$tabla.ColumnCount = 1
$tabla.RowCount = 4

$cs = New-Object System.Windows.Forms.ColumnStyle
$cs.SizeType = [System.Windows.Forms.SizeType]::Percent
$cs.Width = 100
[void]$tabla.ColumnStyles.Add($cs)

$f1 = New-Object System.Windows.Forms.RowStyle
$f1.SizeType = [System.Windows.Forms.SizeType]::Absolute
$f1.Height = 118
[void]$tabla.RowStyles.Add($f1)

$f2 = New-Object System.Windows.Forms.RowStyle
$f2.SizeType = [System.Windows.Forms.SizeType]::Percent
$f2.Height = 100
[void]$tabla.RowStyles.Add($f2)

$f3 = New-Object System.Windows.Forms.RowStyle
$f3.SizeType = [System.Windows.Forms.SizeType]::Absolute
$f3.Height = 112
[void]$tabla.RowStyles.Add($f3)

$f4 = New-Object System.Windows.Forms.RowStyle
$f4.SizeType = [System.Windows.Forms.SizeType]::Absolute
$f4.Height = 50
[void]$tabla.RowStyles.Add($f4)

# --- barra de arriba ---
$panelTop = New-Object System.Windows.Forms.Panel
$panelTop.Dock = [System.Windows.Forms.DockStyle]::Fill

$lblTituloTools = New-Object System.Windows.Forms.Label
$lblTituloTools.Text = (T 'Aplicaciones')
$lblTituloTools.Font = New-Object System.Drawing.Font('Segoe UI Light', 24)
$lblTituloTools.ForeColor = $C_TEXTO
$lblTituloTools.AutoSize = $false
$lblTituloTools.Location = New-Object System.Drawing.Point(34, 10)
$lblTituloTools.Size = New-Object System.Drawing.Size(600, 44)
$lblSubTools = New-Object System.Windows.Forms.Label
$lblSubTools.Text = (T 'Todo lo instalado, con la RAM y el disco reales. Marque Borrar para desinstalar u Optimizar para cerrar y quitar del arranque.')
$lblSubTools.Font = New-Object System.Drawing.Font('Segoe UI', 9.75)
$lblSubTools.ForeColor = $C_TEXTO2
$lblSubTools.AutoSize = $false
$lblSubTools.Location = New-Object System.Drawing.Point(36, 54)
$lblSubTools.Size = New-Object System.Drawing.Size(860, 22)
$lblSubTools.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
$lineaTop = {
    param($o, $e)
    try {
        $g = $e.Graphics
        if ($null -eq $g) { return }
        $l = New-Object System.Drawing.Pen($C_LINEA, 1)
        $g.DrawLine($l, 34, ($o.Height - 1), ($o.Width - 34), ($o.Height - 1))
        $l.Dispose()
    } catch { }
}
$panelTop.add_Paint($lineaTop)
$panelTop.Controls.Add($lblTituloTools)
$panelTop.Controls.Add($lblSubTools)

$lblFiltro = New-Object System.Windows.Forms.Label
$lblFiltro.Text = (T 'Filtrar')
$lblFiltro.Font = New-Object System.Drawing.Font('Segoe UI', 9)
$lblFiltro.ForeColor = $C_TEXTO2
$lblFiltro.Location = New-Object System.Drawing.Point(34, 89)
$lblFiltro.AutoSize = $true

$txtFiltro = New-Object System.Windows.Forms.TextBox
$txtFiltro.Location = New-Object System.Drawing.Point(86, 84)
$txtFiltro.Width = 176
$txtFiltro.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
$txtFiltro.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle

$lblOrden = New-Object System.Windows.Forms.Label
$lblOrden.Text = (T 'Ordenar:')
$lblOrden.Font = New-Object System.Drawing.Font('Segoe UI', 9)
$lblOrden.ForeColor = $C_TEXTO2
$lblOrden.Location = New-Object System.Drawing.Point(278, 89)
$lblOrden.AutoSize = $true

$cmbOrden = New-Object System.Windows.Forms.ComboBox
$cmbOrden.Location = New-Object System.Drawing.Point(336, 84)
$cmbOrden.Width = 196
$cmbOrden.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
[void]$cmbOrden.Items.Add('Mayor uso')
[void]$cmbOrden.Items.Add('Mas RAM')
[void]$cmbOrden.Items.Add('Mas disco')
[void]$cmbOrden.Items.Add('Nunca abierta')
[void]$cmbOrden.Items.Add('Sin usar hace 60 dias')
[void]$cmbOrden.Items.Add('Nombre (A-Z)')
$cmbOrden.SelectedIndex = 0

$btnRefrescar = New-Boton (T 'Volver a medir') 156
$btnRefrescar.Location = New-Object System.Drawing.Point(544, 84)
$btnRefrescar.Size = New-Object System.Drawing.Size(156, 30)

$btnTamanos = New-Boton (T 'Calcular tamaños') 104
$btnTamanos.Location = New-Object System.Drawing.Point(712, 84)
$btnTamanos.Size = New-Object System.Drawing.Size(104, 30)

$btnOrden = New-Desplegable $cmbOrden 196 30
$btnOrden.Location = New-Object System.Drawing.Point(336, 84)

$panelTop.Controls.Add($lblFiltro)
$panelTop.Controls.Add($txtFiltro)
$panelTop.Controls.Add($lblOrden)
$panelTop.Controls.Add($cmbOrden)
$panelTop.Controls.Add($btnOrden)
$panelTop.Controls.Add($btnRefrescar)
$panelTop.Controls.Add($btnTamanos)

$btnOptimizables = Add-BotonMedir $panelTop {
    Mostrar-Optimizables
    Invoke-Refrescar
} 18
$btnOptimizables.Text = 'Ver que optimizar'
Set-BotonAcento $btnOptimizables 9.5

# --- la tabla ---
$grid = New-Object System.Windows.Forms.DataGridView
$grid.Dock = [System.Windows.Forms.DockStyle]::Fill
$grid.AllowUserToAddRows = $false
$grid.AllowUserToDeleteRows = $false
$grid.AllowUserToResizeRows = $false
$grid.RowHeadersVisible = $false
$grid.SelectionMode = [System.Windows.Forms.DataGridViewSelectionMode]::FullRowSelect
$grid.MultiSelect = $false
$grid.BackgroundColor = $C_FILA
$grid.GridColor = $C_LINEA
$grid.AlternatingRowsDefaultCellStyle.BackColor = $C_FILA
$grid.RowTemplate.Height = $script:AltoFila
$grid.ColumnHeadersHeight = 40
$grid.CellBorderStyle = [System.Windows.Forms.DataGridViewCellBorderStyle]::SingleHorizontal
$grid.ColumnHeadersBorderStyle = [System.Windows.Forms.DataGridViewHeaderBorderStyle]::None
$grid.RowHeadersBorderStyle = [System.Windows.Forms.DataGridViewHeaderBorderStyle]::None
$grid.BorderStyle = [System.Windows.Forms.BorderStyle]::None
$grid.DefaultCellStyle.Padding = New-Object System.Windows.Forms.Padding(8, 0, 8, 0)
$grid.ColumnHeadersDefaultCellStyle.Padding = New-Object System.Windows.Forms.Padding(8, 0, 8, 0)
$grid.ColumnHeadersDefaultCellStyle.Font = New-Object System.Drawing.Font('Segoe UI', 8.25, [System.Drawing.FontStyle]::Bold)
$grid.ColumnHeadersDefaultCellStyle.ForeColor = $C_TEXTO2
$grid.DefaultCellStyle.Font = New-Object System.Drawing.Font('Segoe UI', 9.75)
$grid.EditMode = [System.Windows.Forms.DataGridViewEditMode]::EditOnEnter
$grid.AutoSizeColumnsMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::None

function Add-Col {
    param($Nombre, $Titulo, $Ancho, $Tipo, $Alinear)
    $c = $null
    if ($Tipo -eq 'check') {
        $c = New-Object System.Windows.Forms.DataGridViewCheckBoxColumn
    } else {
        $c = New-Object System.Windows.Forms.DataGridViewTextBoxColumn
    }
    $c.Name = $Nombre
    $c.HeaderText = $Titulo
    $c.Width = $Ancho
    $c.SortMode = [System.Windows.Forms.DataGridViewColumnSortMode]::NotSortable
    if ($Tipo -ne 'check') { $c.ReadOnly = $true }
    if ($null -ne $Alinear) {
        $c.DefaultCellStyle.Alignment = $Alinear
        $c.HeaderCell.Style.Alignment = $Alinear
    }
    return $c
}

$mIzq = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleLeft
$mDer = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleRight
$mCen = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleCenter

$colIcono = New-Object System.Windows.Forms.DataGridViewImageColumn
$colIcono.Name = 'Icono'
$colIcono.HeaderText = ''
$colIcono.Width = 46
$colIcono.ImageLayout = [System.Windows.Forms.DataGridViewImageCellLayout]::Zoom
$colIcono.SortMode = [System.Windows.Forms.DataGridViewColumnSortMode]::NotSortable
$colIcono.ReadOnly = $true
$colIcono.DefaultCellStyle.NullValue = $null
$colIcono.DefaultCellStyle.Alignment = $mCen
$colIcono.DefaultCellStyle.Padding = New-Object System.Windows.Forms.Padding(6, 5, 6, 5)
[void]$grid.Columns.Add($colIcono)
[void]$grid.Columns.Add((Add-Col 'Flecha' '' 34 'text' $mCen))
$grid.Columns['Flecha'].DefaultCellStyle.Font = New-Object System.Drawing.Font('Segoe MDL2 Assets', 9)
[void]$grid.Columns.Add((Add-Col 'Nombre' 'Nombre' 160 'text' $mIzq))
[void]$grid.Columns.Add((Add-Col 'Ram' 'RAM' 72 'text' $mDer))
[void]$grid.Columns.Add((Add-Col 'Disco' 'Disco' 68 'text' $mDer))
[void]$grid.Columns.Add((Add-Col 'Veces' 'Veces' 60 'text' $mDer))
[void]$grid.Columns.Add((Add-Col 'Tiempo' 'Tiempo' 82 'text' $mDer))
[void]$grid.Columns.Add((Add-Col 'Ultima' 'Último uso' 92 'text' $mIzq))
[void]$grid.Columns.Add((Add-Col 'Borrar' 'Borrar' 48 'check' $mCen))
[void]$grid.Columns.Add((Add-Col 'Optimizar' 'Optimizar' 68 'check' $mCen))
[void]$grid.Columns.Add((Add-Col 'Candidata' 'Candidata' 68 'text' $mCen))
[void]$grid.Columns.Add((Add-Col 'Nota' 'Nota' 120 'text' $mIzq))
$grid.Columns['Nota'].AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::Fill
$grid.Columns['Veces'].Visible = $false
$grid.Columns['Ultima'].Visible = $false
$grid.Columns['Candidata'].Visible = $false
$grid.Columns['Tiempo'].Visible = $false
$grid.Columns['Nombre'].Width = 300
$grid.Columns['Ram'].Width = 88
$grid.Columns['Disco'].Width = 88
$grid.Columns['Borrar'].Width = 64
$grid.Columns['Optimizar'].Width = 88

$script:Titulos = @{
    Flecha = ''
    Nombre = 'Nombre'
    Ram = 'RAM'
    Disco = 'Disco'
    Veces = 'Veces'
    Tiempo = 'Tiempo'
    Ultima = 'Último uso'
    Borrar = 'Borrar'
    Optimizar = 'Optimizar'
    Candidata = 'Candidata'
    Nota = 'Nota'
}

# --- panel de detalle ---
$panelDetalle = New-Object System.Windows.Forms.Panel
$panelDetalle.Dock = [System.Windows.Forms.DockStyle]::Fill
$panelDetalle.BackColor = $C_PANEL
$panelDetalle.add_Paint({
    param($o, $e)
    try {
        $g = $e.Graphics
        $l = New-Object System.Drawing.Pen($C_LINEA, 1)
        $g.DrawLine($l, 0, 0, $o.Width, 0)
        $l.Dispose()
        $b = New-Object System.Drawing.SolidBrush($C_ACENTO)
        $g.FillRectangle($b, 0, 18, 3, ([int]$o.Height - 36))
        $b.Dispose()
    } catch { }
})

$lblDetalleTitulo = New-Object System.Windows.Forms.Label
$lblDetalleTitulo.Text = (T 'Detalle')
$lblDetalleTitulo.Location = New-Object System.Drawing.Point(34, 16)
$lblDetalleTitulo.AutoSize = $true
$lblDetalleTitulo.Font = New-Object System.Drawing.Font('Segoe UI', 11.5, [System.Drawing.FontStyle]::Bold)
$lblDetalleTitulo.ForeColor = $C_TEXTO

$lblDetalleTexto = New-Object System.Windows.Forms.Label
$lblDetalleTexto.Text = (T 'Pulse la flecha de una aplicación para ver su ficha.')
$lblDetalleTexto.Location = New-Object System.Drawing.Point(36, 44)
$lblDetalleTexto.AutoSize = $false
$lblDetalleTexto.Size = New-Object System.Drawing.Size(700, 58)
$lblDetalleTexto.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
$lblDetalleTexto.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
$lblDetalleTexto.ForeColor = $C_TEXTO2

$btnAbrirCarpeta = New-Boton (T 'Abrir carpeta') 150
$btnAbrirCarpeta.Size = New-Object System.Drawing.Size(150, 32)
$btnAbrirCarpeta.Location = New-Object System.Drawing.Point(690, 20)
$btnAbrirCarpeta.add_Click({
    try {
        $fila = $grid.CurrentRow
        if ($null -eq $fila) { return }
        $a = $fila.Tag
        if ($null -eq $a) { return }
        Abrir-Carpeta ([string]$a.CarpetaRaw) ([string]$a.RutaExe)
    } catch { }
})
$panelDetalle.Width = [int]$lblDetalleTexto.Right + 34
$panelDetalle.Controls.Add($lblDetalleTitulo)
$panelDetalle.Controls.Add($lblDetalleTexto)
$panelDetalle.Controls.Add($btnAbrirCarpeta)
$panelDetalle.Tag = @{ Boton = $btnAbrirCarpeta }
$panelDetalle.add_Resize({
    param($o, $e)
    try {
        $b = $o.Tag.Boton
        if ($null -eq $b) { return }
        $b.Location = New-Object System.Drawing.Point(([int]$o.ClientSize.Width - [int]$b.Width - 34), 20)
    } catch { }
})

# --- barra de abajo ---
$panelBottom = New-Object System.Windows.Forms.Panel
$panelBottom.Dock = [System.Windows.Forms.DockStyle]::Fill
$panelBottom.add_Paint({
    param($o, $e)
    try {
        $l = New-Object System.Drawing.Pen($C_LINEA, 1)
        $e.Graphics.DrawLine($l, 0, 0, $o.Width, 0)
        $l.Dispose()
    } catch { }
})

$lblEstado = New-Object System.Windows.Forms.Label
$lblEstado.Text = (T 'Listo.')
$lblEstado.Location = New-Object System.Drawing.Point(34, 16)
$lblEstado.AutoSize = $false
$lblEstado.Size = New-Object System.Drawing.Size(300, 20)
$lblEstado.AutoEllipsis = $true
$lblEstado.Font = New-Object System.Drawing.Font('Segoe UI', 9)
$lblEstado.ForeColor = $C_TEXTO2

$btnAplicar = New-Object System.Windows.Forms.Button
$btnAplicar.Text = (T 'Aplicar')
$btnRegistro = New-Object System.Windows.Forms.Button
$btnRegistro.Text = (T 'Activar registro')
$btnRegistro.Location = New-Object System.Drawing.Point(514, 10)
$btnRegistro.Size = New-Object System.Drawing.Size(150, 30)
$btnRegistro.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right

$btnChequeo = New-Object System.Windows.Forms.Button
$btnChequeo.Text = (T 'Diagnóstico')
$btnChequeo.Location = New-Object System.Drawing.Point(672, 10)
$btnChequeo.Size = New-Object System.Drawing.Size(88, 30)
$btnChequeo.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right

$btnAplicar.Location = New-Object System.Drawing.Point(768, 10)
$btnAplicar.Size = New-Object System.Drawing.Size(88, 30)
$btnAplicar.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right

$btnSalir = New-Object System.Windows.Forms.Button
$btnSalir.Text = (T 'Salir')
$btnSalir.Location = New-Object System.Drawing.Point(864, 10)
$btnSalir.Size = New-Object System.Drawing.Size(88, 30)
$btnSalir.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right

$panelBottom.Controls.Add($lblEstado)
$panelBottom.Controls.Add($btnRegistro)
$panelBottom.Controls.Add($btnChequeo)
$panelBottom.Controls.Add($btnAplicar)
$panelBottom.Controls.Add($btnSalir)

# Boton visible para borrar: usa las casillas marcadas o, si no hay, la fila abierta.
$script:SoloBorrar = $false
$btnBorrarApp = New-Boton 'Borrar programa' 160
$btnBorrarApp.Location = New-Object System.Drawing.Point(344, 10)
$btnBorrarApp.Size = New-Object System.Drawing.Size(160, 30)
$btnBorrarApp.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
$btnBorrarApp.BackColor = $C_ROJO
$btnBorrarApp.ForeColor = [System.Drawing.Color]::White
$btnBorrarApp.FlatAppearance.BorderSize = 0
$btnBorrarApp.FlatAppearance.MouseOverBackColor = [System.Windows.Forms.ControlPaint]::Light($C_ROJO, 0.2)
$btnBorrarApp.Font = New-Object System.Drawing.Font('Segoe UI', 9.5, [System.Drawing.FontStyle]::Bold)
$btnBorrarApp.add_Click({
    $filaPuesta = $null
    try {
        $marcadas = 0
        foreach ($r in $grid.Rows) { if ($null -ne $r.Tag -and [bool]$r.Cells['Borrar'].Value) { $marcadas = $marcadas + 1 } }
        if ($marcadas -eq 0 -and $null -ne $script:Abierta) {
            foreach ($r in $grid.Rows) {
                if ([object]::ReferenceEquals($r.Tag, $script:Abierta) -and -not $r.Cells['Borrar'].ReadOnly) {
                    $r.Cells['Borrar'].Value = $true
                    $filaPuesta = $r
                    $marcadas = 1
                    break
                }
            }
        }
        if ($marcadas -eq 0) {
            [void][System.Windows.Forms.MessageBox]::Show('Primero haga clic en el nombre del programa, o marque su casilla en la columna Borrar.', 'Borrar programa')
            return
        }
        $script:SoloBorrar = $true
        $btnAplicar.PerformClick()
    } catch {
    } finally {
        $script:SoloBorrar = $false
        # Si se cancelo, no dejar marcada la casilla que puso este boton.
        try { if ($null -ne $filaPuesta -and $null -ne $filaPuesta.DataGridView) { $filaPuesta.Cells['Borrar'].Value = $false } } catch { }
    }
})
$panelBottom.Controls.Add($btnBorrarApp)

# Los botones se colocan desde el borde derecho real: con Anchor quedaban fuera de la ventana.
$panelBottom.Tag = @{ Botones = @($btnSalir, $btnBorrarApp, $btnAplicar, $btnChequeo, $btnRegistro); Estado = $lblEstado }
foreach ($b in $panelBottom.Tag.Botones) { $b.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left }
$panelBottom.add_Layout({
    param($o, $e)
    try {
        $x = [int]$o.ClientSize.Width - 24
        foreach ($b in $o.Tag.Botones) {
            $x = $x - [int]$b.Width
            $b.Location = New-Object System.Drawing.Point($x, 10)
            $x = $x - 8
        }
        $o.Tag.Estado.Width = [Math]::Max(0, $x - 34)
    } catch { }
})

[void]$tabla.Controls.Add($panelTop, 0, 0)
Add-GrillaConBarra $tabla $grid 0 1 34
Add-CasillaOscura $grid 'Borrar' $C_ROJO
Add-CasillaOscura $grid 'Optimizar' $C_VERDE
Add-HoverFila $grid
[void]$tabla.Controls.Add($panelDetalle, 0, 2)
[void]$tabla.Controls.Add($panelBottom, 0, 3)

# --- barra lateral y vistas ---
$panelLateral = New-Object System.Windows.Forms.Panel
$panelLateral.Dock = [System.Windows.Forms.DockStyle]::Left
$panelLateral.Width = 224
$panelLateral.BackColor = $C_LATERAL
$panelLateral.add_Paint({
    param($o, $e)
    try {
        $l = New-Object System.Drawing.Pen($C_LINEA, 1)
        $e.Graphics.DrawLine($l, ([int]$o.Width - 1), 0, ([int]$o.Width - 1), [int]$o.Height)
        $l.Dispose()
    } catch { }
})

$marcaLateral = New-Object System.Windows.Forms.Panel
$marcaLateral.Dock = [System.Windows.Forms.DockStyle]::Top
$marcaLateral.Height = 96
$marcaLateral.BackColor = $C_LATERAL
if ($null -ne $script:IconoGrande) {
    $logoLateral = New-Object System.Windows.Forms.PictureBox
    $logoLateral.Image = $script:IconoGrande.ToBitmap()
    $logoLateral.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::StretchImage
    $logoLateral.Size = New-Object System.Drawing.Size(34, 34)
    $logoLateral.Location = New-Object System.Drawing.Point(20, 24)
    $marcaLateral.Controls.Add($logoLateral)
}
$lblMarcaLateral = New-Object System.Windows.Forms.Label
$lblMarcaLateral.Text = (T 'Marea')
$lblMarcaLateral.Font = New-Object System.Drawing.Font('Segoe UI', 16, [System.Drawing.FontStyle]::Bold)
$lblMarcaLateral.ForeColor = $C_BLANCO
$lblMarcaLateral.AutoSize = $true
$lblMarcaLateral.Location = New-Object System.Drawing.Point(64, 22)
$marcaLateral.Controls.Add($lblMarcaLateral)
$lblKicker = New-Object System.Windows.Forms.Label
$lblKicker.Text = (T 'OPTIMIZADOR DE PC')
$lblKicker.Font = New-Object System.Drawing.Font('Segoe UI', 8)
$lblKicker.ForeColor = $C_TEXTO2
$lblKicker.AutoSize = $false
$lblKicker.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
$lblKicker.Size = New-Object System.Drawing.Size(152, 22)
$lblKicker.Location = New-Object System.Drawing.Point(66, 52)
$marcaLateral.Controls.Add($lblKicker)

$hostVistas = New-Object System.Windows.Forms.Panel
$hostVistas.Dock = [System.Windows.Forms.DockStyle]::Fill
$hostVistas.BackColor = $C_FONDO

$vistaTools = New-Vista 'tools'
$vistaTools.Controls.Add($tabla)
[void]$hostVistas.Controls.Add((New-VistaHome))
[void]$hostVistas.Controls.Add((New-VistaUpdate))
[void]$hostVistas.Controls.Add((New-VistaDrivers))
[void]$hostVistas.Controls.Add((New-VistaReparar))
[void]$hostVistas.Controls.Add((New-VistaAligerar))
[void]$hostVistas.Controls.Add((New-VistaBoost))
[void]$hostVistas.Controls.Add($vistaTools)
[void]$hostVistas.Controls.Add((New-VistaJuegos))
[void]$hostVistas.Controls.Add((New-VistaAjustes))

$listaItems = @()
foreach ($v in $script:Vistas) { $listaItems += (New-ItemLateral $v) }
$itemAjustes = $listaItems[$listaItems.Count - 1]
$itemAjustes.Dock = [System.Windows.Forms.DockStyle]::None
$itemAjustes.Location = New-Object System.Drawing.Point(0, 480)
try { $itemAjustes.Tag.Titulo.Visible = $false } catch { }
$panelLateral.Controls.Add($itemAjustes)
for ($k = $listaItems.Count - 2; $k -ge 0; $k--) { [void]$panelLateral.Controls.Add($listaItems[$k]) }
[void]$panelLateral.Controls.Add($marcaLateral)
$panelLateral.Tag = @{ Ajustes = $itemAjustes }
$ubicarAjustes = {
    param($o, $e)
    try {
        $d = $o.Tag
        if ($null -eq $d) { return }
        $a = $d.Ajustes
        if ($null -eq $a) { return }
        $a.Location = New-Object System.Drawing.Point(0, ([int]$o.ClientSize.Height - [int]$a.Height))
    } catch { }
}
$panelLateral.add_Resize($ubicarAjustes)
& $ubicarAjustes $panelLateral $null
$tipAjustes = New-Object System.Windows.Forms.ToolTip
try { $tipAjustes.SetToolTip($itemAjustes, (T 'Ajustes')) } catch { }

$form.Controls.Add($hostVistas)
$form.Controls.Add($panelLateral)

# ---------------------------------------------------------------------
#  Nota corta de cada fila.
# ---------------------------------------------------------------------
function Set-Nota {
    param($App)
    $notas = New-Object System.Collections.ArrayList
    if ($App.Sistema) { [void]$notas.Add((T 'sistema')) }
    if ($App.TamDisco -lt 0) { [void]$notas.Add((T 'sin tamano')) }
    if (-not $App.Sistema) {
        if ($App.EnUso) {
            [void]$notas.Add((T 'en uso ahora'))
        } elseif (-not $App.TieneDato) {
            [void]$notas.Add((T 'sin datos de uso'))
        } elseif ($App.Ultima -eq '' -and $App.AccesoExeTxt -ne '') {
            [void]$notas.Add('acceso exe ' + $App.AccesoExeTxt)
        }
    }
    if ($App.Optimizable) { $notas.Insert(0, 'optimizable: ' + $App.Optimizable) }
    $App.Nota = ($notas -join ', ')
}

# ---------------------------------------------------------------------
#  Detalle de la app elegida.
# ---------------------------------------------------------------------
function Mostrar-Detalle {
    param($App)
    if ($null -eq $App) {
        $lblDetalleTitulo.Text = (T 'Detalle')
        $lblDetalleTexto.Text = (T 'Pulse la flecha de una aplicación para ver su ficha.')
        return
    }
    $t = [string]$App.Nombre
    if ($App.Version -ne '') { $t = $t + '   -   version ' + $App.Version }
    if ($App.TamDisco -ge 0) { $t = $t + '   -   ' + (Format-Tamano $App.TamDisco) }
    if ($App.Sistema) { $t = $t + '   -   sistema' }
    $lblDetalleTitulo.Text = $t

    $uso = ''
    if ($App.EnUso) { $uso = 'En uso ahora mismo.' }
    if ($App.TiempoMin -ge 0) {
        $u = 'Registro propio: ' + [string]$App.Veces + ' apertura(s)'
        if ($App.TiempoTxt -ne '') { $u = $u + ', ' + $App.TiempoTxt + ' de uso' }
        if ($script:UsoDesde -ne '') { $u = $u + ' (mide desde ' + $script:UsoDesde + ')' }
        $u = $u + '.'
        if ($uso -eq '') { $uso = $u } else { $uso = $uso + ' ' + $u }
    } elseif ($App.TieneDato) {
        $u = ''
        if ($App.Veces -ge 0) { $u = 'Windows registro ' + $App.Veces + ' apertura(s)' }
        else { $u = 'Windows tiene un registro de esta app' }
        if ($App.Ultima -ne '') { $u = $u + ', ultima vez el ' + $App.Ultima }
        $u = $u + '.'
        if ($uso -eq '') { $uso = $u } else { $uso = $uso + ' ' + $u }
    } elseif (-not $App.EnUso) {
        $uso = 'Windows no tiene ningun registro de uso de esta app.'
    }
    if ($App.AccesoExeTxt -ne '') {
        $uso = $uso + ' Último acceso al archivo .exe: ' + $App.AccesoExeTxt + ' (dato secundario, no es uso real).'
    }
    $lblDetalleTexto.Text = (Get-Descripcion $App) + "`r`n" + $uso
}

# ---------------------------------------------------------------------
#  Boton de registro: dice si esta activo o no.
# ---------------------------------------------------------------------
function Actualizar-BotonRegistro {
    $est = Get-EstadoRegistro
    if ($est.Activo) {
        $btnRegistro.Text = (T 'Detener registro')
        $btnRegistro.ForeColor = $C_NARANJO
    } else {
        $btnRegistro.Text = (T 'Activar registro')
        $btnRegistro.ForeColor = $C_TEXTO
    }
}

# ---------------------------------------------------------------------
#  Ventana con el chequeo completo.
# ---------------------------------------------------------------------
function Mostrar-Chequeo {
    param([string]$Texto)
    $f = New-Object System.Windows.Forms.Form
    $f.Text = (T 'Chequeo de la PC')
    $f.Size = New-Object System.Drawing.Size(800, 620)
    $f.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
    $f.MinimizeBox = $false
    $tab = New-Object System.Windows.Forms.TableLayoutPanel
    $tab.Dock = [System.Windows.Forms.DockStyle]::Fill
    $tab.ColumnCount = 1
    $tab.RowCount = 2
    $c1 = New-Object System.Windows.Forms.ColumnStyle
    $c1.SizeType = [System.Windows.Forms.SizeType]::Percent
    $c1.Width = 100
    [void]$tab.ColumnStyles.Add($c1)
    $f1 = New-Object System.Windows.Forms.RowStyle
    $f1.SizeType = [System.Windows.Forms.SizeType]::Percent
    $f1.Height = 100
    [void]$tab.RowStyles.Add($f1)
    $f2 = New-Object System.Windows.Forms.RowStyle
    $f2.SizeType = [System.Windows.Forms.SizeType]::Absolute
    $f2.Height = 50
    [void]$tab.RowStyles.Add($f2)
    $txt = New-Object System.Windows.Forms.TextBox
    $txt.Multiline = $true
    $txt.ReadOnly = $true
    $txt.ScrollBars = [System.Windows.Forms.ScrollBars]::Vertical
    $txt.Dock = [System.Windows.Forms.DockStyle]::Fill
    $txt.Font = New-Object System.Drawing.Font('Consolas', 9)
    $txt.Text = $Texto
    $pan = New-Object System.Windows.Forms.Panel
    $pan.Dock = [System.Windows.Forms.DockStyle]::Fill
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = (T 'Cerrar')
    $btn.Size = New-Object System.Drawing.Size(100, 32)
    $btn.Location = New-Object System.Drawing.Point(670, 9)
    $btn.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
    $btn.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $btn.Anchor = 'Top, Left'
    $pan.Width = 786
    $btn.Left = 670
    $btn.Anchor = 'Top, Right'
    $pan.Controls.Add($btn)
    Add-TextoEnCaja $tab $txt 0 0
    [void]$tab.Controls.Add($pan, 0, 1)
    $f.Controls.Add($tab)
    $f.AcceptButton = $btn
    $f.CancelButton = $btn
    Set-TemaDialogo $f
    [void]$f.ShowDialog($form)
    $f.Dispose()
}

# ---------------------------------------------------------------------
#  Desenfoque simple (box blur) sobre un bitmap chico.
# ---------------------------------------------------------------------
function Desenfocar-Bitmap {
    param($Bmp, [int]$Pasadas)
    $w = $Bmp.Width
    $h = $Bmp.Height
    if ($w -lt 3 -or $h -lt 3) { return $Bmp }
    $rect = New-Object System.Drawing.Rectangle(0, 0, $w, $h)
    $datos = $Bmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadWrite, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $stride = $datos.Stride
    $bytes = $stride * $h
    $buf = New-Object byte[] $bytes
    [System.Runtime.InteropServices.Marshal]::Copy($datos.Scan0, $buf, 0, $bytes)
    $paso = 0
    while ($paso -lt $Pasadas) {
        $nuevo = New-Object byte[] $bytes
        [Array]::Copy($buf, $nuevo, $bytes)
        $y = 0
        while ($y -lt $h) {
            $x = 0
            while ($x -lt $w) {
                $base = $y * $stride + $x * 3
                $c = 0
                while ($c -lt 3) {
                    $suma = 0
                    $cuenta = 0
                    $dy = -1
                    while ($dy -le 1) {
                        $yy = $y + $dy
                        if ($yy -ge 0 -and $yy -lt $h) {
                            $dx = -1
                            while ($dx -le 1) {
                                $xx = $x + $dx
                                if ($xx -ge 0 -and $xx -lt $w) {
                                    $suma = $suma + [int]$buf[$yy * $stride + $xx * 3 + $c]
                                    $cuenta = $cuenta + 1
                                }
                                $dx = $dx + 1
                            }
                        }
                        $dy = $dy + 1
                    }
                    if ($cuenta -gt 0) { $nuevo[$base + $c] = [byte][Math]::Floor($suma / $cuenta) }
                    $c = $c + 1
                }
                $x = $x + 1
            }
            $y = $y + 1
        }
        $buf = $nuevo
        $paso = $paso + 1
    }
    [System.Runtime.InteropServices.Marshal]::Copy($buf, 0, $datos.Scan0, $bytes)
    $Bmp.UnlockBits($datos)
    return $Bmp
}

# ---------------------------------------------------------------------
#  Foto borrosa de la ventana principal, para el fondo de la ficha.
#  Si algo falla devuelve $null y la ficha queda con el fondo liso.
# ---------------------------------------------------------------------
function Get-FondoBorroneado {
    param([int]$Ancho, [int]$Alto)
    try {
        if ($Ancho -lt 60 -or $Alto -lt 60) { return $null }
        $captura = New-Object System.Drawing.Bitmap($form.Width, $form.Height)
        $destino = New-Object System.Drawing.Rectangle(0, 0, $form.Width, $form.Height)
        $form.DrawToBitmap($captura, $destino)
        $pw = [int]($captura.Width / 16)
        $ph = [int]($captura.Height / 16)
        if ($pw -lt 8) { $pw = 8 }
        if ($ph -lt 8) { $ph = 8 }
        $chico = New-Object System.Drawing.Bitmap($pw, $ph, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
        $g1 = [System.Drawing.Graphics]::FromImage($chico)
        $g1.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::Bilinear
        $g1.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
        $g1.DrawImage($captura, 0, 0, $pw, $ph)
        $g1.Dispose()
        $captura.Dispose()
        $chico = Desenfocar-Bitmap $chico 2
        $grande = New-Object System.Drawing.Bitmap($Ancho, $Alto, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
        $g2 = [System.Drawing.Graphics]::FromImage($grande)
        $g2.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g2.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
        $g2.DrawImage($chico, 0, 0, $Ancho, $Alto)
        $g2.Dispose()
        $chico.Dispose()
        return $grande
    } catch {
        return $null
    }
}

# ---------------------------------------------------------------------
#  Ficha de la aplicacion, en ventana propia sobre el fondo borroso.
# ---------------------------------------------------------------------
$script:VeloFicha = $null
$script:VeloBmp = $null

function Cerrar-Ficha {
    $script:FichaVelo = $null
    $script:FichaCard = $null
    if ($null -ne $script:VeloFicha) {
        try { $form.Controls.Remove($script:VeloFicha) } catch { }
        try { $script:VeloFicha.Dispose() } catch { }
        $script:VeloFicha = $null
    }
    if ($null -ne $script:VeloBmp) {
        try { $script:VeloBmp.Dispose() } catch { }
        $script:VeloBmp = $null
    }
}

function Reubicar-Ficha {
    try {
        $velo = $script:FichaVelo
        $card = $script:FichaCard
        if ($null -eq $velo -or $null -eq $card) { return }
        $an = [int]$velo.ClientSize.Width
        $al = [int]$velo.ClientSize.Height
        if ($an -lt 240 -or $al -lt 200) { return }
        $cx = [int](($an - $card.Width) / 2)
        $cy = [int](($al - $card.Height) / 2)
        if ($cx -lt 8) { $cx = 8 }
        if ($cy -lt 8) { $cy = 8 }
        $card.Location = New-Object System.Drawing.Point($cx, $cy)
    } catch { }
}

function Mostrar-Ficha {
    param($App)
    if ($null -eq $App) { return }
    Cerrar-Ficha
    $an = [int]$form.ClientSize.Width
    $al = [int]$form.ClientSize.Height
    if ($an -lt 240 -or $al -lt 240) { return }
    $script:VeloBmp = Get-FondoBorroneado $an $al

    $velo = New-Object System.Windows.Forms.Panel
    $velo.Dock = [System.Windows.Forms.DockStyle]::None
    $velo.Bounds = New-Object System.Drawing.Rectangle(0, 0, $an, $al)
    $velo.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
    $velo.BackColor = $C_FONDO
    $velo.add_Paint({
        param($o, $e)
        try {
            $gg = $e.Graphics
            if ($null -ne $script:VeloBmp) {
                $gg.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                $gg.DrawImage($script:VeloBmp, 0, 0, $o.Width, $o.Height)
            } else {
                $gg.Clear($C_FONDO)
            }
            $negro = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(96, 3, 6, 12))
            $gg.FillRectangle($negro, 0, 0, $o.Width, $o.Height)
            $negro.Dispose()
        } catch { }
    })
    $velo.add_Click({ Cerrar-Ficha })

    $desc = [string](Get-Descripcion $App)
    $lineas = [int][Math]::Ceiling($desc.Length / 90.0)
    if ($lineas -lt 2) { $lineas = 2 }
    $altoTxt = [int]($lineas * 20)
    $altoCard = [int](172 + $altoTxt + 62)
    if ($altoCard -lt 306) { $altoCard = 306 }
    if ($altoCard -gt 520) { $altoCard = 520 }

    $card = New-Object System.Windows.Forms.Panel
    $card.BackColor = $C_PANEL
    $card.Size = New-Object System.Drawing.Size(720, $altoCard)
    $card.add_Paint({
        param($o, $e)
        try {
            $g = $e.Graphics
            $pl = New-Object System.Drawing.Pen($C_LINEA2, 1)
            $g.DrawRectangle($pl, 0, 0, ($o.Width - 1), ($o.Height - 1))
            $pl.Dispose()
            $bar = New-Object System.Drawing.SolidBrush($C_ACENTO)
            $g.FillRectangle($bar, 0, 0, 3, $o.Height)
            $bar.Dispose()
            $pl2 = New-Object System.Drawing.Pen($C_LINEA, 1)
            $g.DrawLine($pl2, 28, 80, ($o.Width - 28), 80)
            $pl2.Dispose()
        } catch { }
    })

    $datos = New-Object System.Collections.ArrayList
    if ($App.Editor -ne '') { [void]$datos.Add('Editor: ' + $App.Editor) }
    if ($App.Version -ne '') { [void]$datos.Add('Version ' + $App.Version) }
    if ($App.TamDisco -ge 0) { [void]$datos.Add('Disco: ' + (Format-Tamano $App.TamDisco)) }
    [void]$datos.Add('RAM ahora: ' + (Format-Tamano $App.Ram))
    if ($App.Tipo -eq 'Store') { [void]$datos.Add('App de la Store') }

    $uso = ''
    if ($App.EnUso) { $uso = 'En uso ahora mismo. ' }
    if ($App.TiempoMin -ge 0) {
        $u = 'Registro propio: ' + [string]$App.Veces + ' apertura(s)'
        if ($App.TiempoTxt -ne '') { $u = $u + ', ' + $App.TiempoTxt + ' de uso' }
        if ($script:UsoDesde -ne '') { $u = $u + ' (mide desde ' + $script:UsoDesde + ')' }
        $uso = $uso + $u + '.'
    } elseif ($App.TieneDato) {
        $u = ''
        if ($App.Veces -ge 0) { $u = 'Windows registro ' + $App.Veces + ' apertura(s)' }
        else { $u = 'Windows tiene un registro de esta app' }
        if ($App.Ultima -ne '') { $u = $u + ', ultimo uso el ' + $App.Ultima }
        $uso = $uso + $u + '.'
    } else {
        $uso = $uso + 'Sin datos de uso: Windows no tiene registro y el registro propio todavía no la vio.'
    }
    if ($App.AccesoExeTxt -ne '') {
        $uso = $uso + ' Último acceso al archivo .exe: ' + $App.AccesoExeTxt + ' (dato secundario, no es uso real).'
    }

    $picIco = New-Object System.Windows.Forms.PictureBox
    $picIco.Location = New-Object System.Drawing.Point(28, 24)
    $picIco.Size = New-Object System.Drawing.Size(44, 44)
    $picIco.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
    $picIco.BackColor = $C_PANEL
    try {
        $ic = Get-IconoDeApp $App
        if ($null -ne $ic) { $picIco.Image = $ic.ToBitmap() }
    } catch { }

    $lblNombre = New-Object System.Windows.Forms.Label
    $lblNombre.Text = [string]$App.Nombre
    $lblNombre.Location = New-Object System.Drawing.Point(88, 30)
    $lblNombre.AutoSize = $false
    $lblNombre.Size = New-Object System.Drawing.Size(600, 34)
    $lblNombre.Font = New-Object System.Drawing.Font('Segoe UI', 15, [System.Drawing.FontStyle]::Bold)
    $lblNombre.ForeColor = $C_TEXTO

    $lblDatos = New-Object System.Windows.Forms.Label
    $lblDatos.Text = ($datos -join '   |   ')
    $lblDatos.Location = New-Object System.Drawing.Point(28, 92)
    $lblDatos.AutoSize = $false
    $lblDatos.Size = New-Object System.Drawing.Size(664, 22)
    $lblDatos.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
    $lblDatos.ForeColor = $C_TEXTO2

    $lblUso = New-Object System.Windows.Forms.Label
    $lblUso.Text = $uso
    $lblUso.Location = New-Object System.Drawing.Point(28, 118)
    $lblUso.AutoSize = $false
    $lblUso.Size = New-Object System.Drawing.Size(664, 46)
    $lblUso.Font = New-Object System.Drawing.Font('Segoe UI', 9.5)
    $lblUso.ForeColor = $C_TEXTO2

    $lblTexto = New-Object System.Windows.Forms.Label
    $lblTexto.Text = $desc
    $lblTexto.Location = New-Object System.Drawing.Point(28, 172)
    $lblTexto.AutoSize = $false
    $lblTexto.Size = New-Object System.Drawing.Size(664, ($altoTxt + 8))
    $lblTexto.Font = New-Object System.Drawing.Font('Segoe UI', 10.5)
    $lblTexto.ForeColor = $C_TEXTO

    $btnCarpeta = New-Object System.Windows.Forms.Button
    $btnCarpeta.Text = (T 'Abrir carpeta')
    $btnCarpeta.Size = New-Object System.Drawing.Size(170, 34)
    $btnCarpeta.Location = New-Object System.Drawing.Point(380, ($altoCard - 56))
    Set-BotonOscuro $btnCarpeta
    $btnCarpeta.add_Click({
        try { Abrir-Carpeta ([string]$App.CarpetaRaw) ([string]$App.RutaExe) } catch { }
    })

    $btnCerrar = New-Object System.Windows.Forms.Button
    $btnCerrar.Text = (T 'Cerrar')
    $btnCerrar.Size = New-Object System.Drawing.Size(130, 34)
    $btnCerrar.Location = New-Object System.Drawing.Point(562, ($altoCard - 56))
    Set-BotonAcento $btnCerrar 9.5
    $btnCerrar.add_Click({ Cerrar-Ficha })

    $card.Controls.Add($picIco)
    $card.Controls.Add($lblNombre)
    $card.Controls.Add($lblDatos)
    $card.Controls.Add($lblUso)
    $card.Controls.Add($lblTexto)
    $card.Controls.Add($btnCarpeta)
    $card.Controls.Add($btnCerrar)

    $script:FichaCard = $card
    $script:FichaVelo = $velo
    $velo.Controls.Add($card)
    $script:VeloFicha = $velo
    $form.Controls.Add($velo)
    $velo.add_Resize({ Reubicar-Ficha })
    $velo.BringToFront()
    Reubicar-Ficha
}

function Abrir-Ficha {
    param($Fila)
    if ($null -eq $Fila) { return }
    $a = $Fila.Tag
    if ($null -eq $a) { return }
    Mostrar-Ficha $a
}

function Pintar-Tabla {
    foreach ($r in $grid.Rows) {
        if ($null -eq $r.Tag) { continue }
        $a = $r.Tag
        $fondo = $C_FILA
        if ([object]::ReferenceEquals($a, $script:Abierta)) {
            $r.Cells['Flecha'].Value = $script:GlyphAbierto
            $r.Cells['Flecha'].Style.ForeColor = $C_ACENTO
            $fondo = $C_SEL
        } else {
            $r.Cells['Flecha'].Value = $script:GlyphCerrado
            $r.Cells['Flecha'].Style.ForeColor = $C_TEXTO3
        }
        $r.DefaultCellStyle.BackColor = $fondo
        $r.DefaultCellStyle.ForeColor = $C_TEXTO
        $r.DefaultCellStyle.SelectionBackColor = $C_SEL
        $r.DefaultCellStyle.SelectionForeColor = $C_BLANCO
        $r.Cells['Candidata'].Style.ForeColor = $C_NARANJO
        if ($a.Optimizable) { $r.Cells['Nota'].Style.ForeColor = $C_VERDE } else { $r.Cells['Nota'].Style.ForeColor = $C_TEXTO2 }
    }
}

function Abrir-Detalle {
    param($Fila)
    if ($null -eq $Fila) { return }
    $a = $Fila.Tag
    if ($null -eq $a) { return }
    if ([object]::ReferenceEquals($a, $script:Abierta)) {
        $script:Abierta = $null
        Mostrar-Detalle $null
    } else {
        $script:Abierta = $a
        Mostrar-Detalle $a
    }
    Pintar-Tabla
}

# ---------------------------------------------------------------------
#  Orden: se ordena la lista real, no el texto de la celda.
# ---------------------------------------------------------------------
$script:Orden = 'Uso'
$script:Dir = 'Desc'

function Get-ListaOrdenada {
    $clave = $script:Orden
    $desc = ($script:Dir -eq 'Desc')
    if ($clave -eq 'Uso') {
        return @($script:Apps | Sort-Object -Property @{ Expression = { $_.Veces }; Ascending = $false }, @{ Expression = { $_.Ram }; Ascending = $false }, @{ Expression = { $_.Nombre }; Ascending = $true })
    }
    if ($clave -eq 'Ram') {
        if ($desc) { return @($script:Apps | Sort-Object -Property Ram -Descending) }
        return @($script:Apps | Sort-Object -Property Ram)
    }
    if ($clave -eq 'Disco') {
        if ($desc) { return @($script:Apps | Sort-Object -Property TamDisco -Descending) }
        return @($script:Apps | Sort-Object -Property TamDisco)
    }
    if ($clave -eq 'Veces') {
        if ($desc) { return @($script:Apps | Sort-Object -Property Veces -Descending) }
        return @($script:Apps | Sort-Object -Property Veces)
    }
    if ($clave -eq 'Ultima') {
        if ($desc) { return @($script:Apps | Sort-Object -Property Dias -Descending) }
        return @($script:Apps | Sort-Object -Property Dias)
    }
    if ($clave -eq 'Candidata' -or $clave -eq 'Nunca') {
        return @($script:Apps | Sort-Object -Property @{ Expression = { $_.RangoUso }; Ascending = $true }, @{ Expression = { $_.Nombre }; Ascending = $true })
    }
    if ($clave -eq 'Viejo') {
        return @($script:Apps | Sort-Object -Property @{ Expression = { $_.Dias }; Ascending = $false }, @{ Expression = { $_.Nombre }; Ascending = $true })
    }
    if ($desc) { return @($script:Apps | Sort-Object -Property Nombre -Descending) }
    return @($script:Apps | Sort-Object -Property Nombre)
}

function Update-Headers {
    foreach ($c in $grid.Columns) {
        $base = $c.Name
        if ($script:Titulos.ContainsKey($c.Name)) { $base = $script:Titulos[$c.Name] }
        $base = (T $base)
        if ($c.Name -eq $script:Orden) {
            if ($script:Dir -eq 'Desc') { $c.HeaderText = $base + ' v' }
            else { $c.HeaderText = $base + ' ^' }
        } else {
            $c.HeaderText = $base
        }
    }
}

function Set-Orden {
    param([string]$Clave, [string]$Dir)
    $script:Orden = $Clave
    $script:Dir = $Dir
    $script:Apps = @(Get-ListaOrdenada)
    Update-Grid $txtFiltro.Text
    Update-Headers
}

# ---------------------------------------------------------------------
#  Llena la tabla desde $script:Apps.
# ---------------------------------------------------------------------
function Update-Grid {
    param([string]$Filtro)
    $grid.SuspendLayout()
    try {
        $grid.Rows.Clear()
        $f = ''
        if ($null -ne $Filtro) { $f = $Filtro.Trim().ToLower() }
        foreach ($a in $script:Apps) {
            if ($a.Sistema) { continue }
            $i = $grid.Rows.Add()
            $r = $grid.Rows[$i]
            $r.Cells['Flecha'].Value = $script:GlyphCerrado
            $r.Cells['Icono'].Value = (Get-IconoLista $a)
            $r.Cells['Nombre'].Value = [string]$a.Nombre
            $r.Cells['Ram'].Value = [string]$a.RamTxt
            $r.Cells['Disco'].Value = [string]$a.DiscoTxt
            $r.Cells['Veces'].Value = [string]$a.VecesTxt
            $r.Cells['Tiempo'].Value = [string]$a.TiempoTxt
            $r.Cells['Ultima'].Value = [string]$a.Ultima
            $r.Cells['Borrar'].Value = [bool]$a.MarcarBorrar
            $r.Cells['Optimizar'].Value = [bool]$a.MarcarOptimizar
            $r.Cells['Candidata'].Value = [string]$a.Candidata
            $r.Cells['Nota'].Value = [string]$a.Nota
            if ($a.Sistema) {
                $r.Cells['Borrar'].ReadOnly = $true
                $r.Cells['Optimizar'].ReadOnly = $true
            }
            $r.Tag = $a
            if ($f -ne '') {
                $n = ([string]$a.Nombre).ToLower()
                if ($n.Contains($f)) { $r.Visible = $true } else { $r.Visible = $false }
            }
        }
        Pintar-Tabla
    } finally {
        $grid.ResumeLayout()
    }
}

# ---------------------------------------------------------------------
#  Relee el sistema, respeta el orden elegido y vuelve a llenar la tabla.
# ---------------------------------------------------------------------
function Invoke-Refrescar {
    $btnRefrescar.Enabled = $false
    $btnTamanos.Enabled = $false
    $btnAplicar.Enabled = $false
    $lblEstado.Text = (T 'Leyendo el sistema...')
    [System.Windows.Forms.Application]::DoEvents()
    try {
        $script:Apps = @(Get-Apps)
    } catch {
        $script:Apps = @()
        [void][System.Windows.Forms.MessageBox]::Show(('No se pudo leer la lista de apps: ' + $_.Exception.Message), 'Optimizador de PC')
    }
    $script:Abierta = $null
    Mostrar-Detalle $null
    $script:Apps = @(Get-ListaOrdenada)
    Update-Grid $txtFiltro.Text
    Update-Headers
    Actualizar-BotonRegistro

    $conDato = 0
    $cand = 0
    foreach ($a in $script:Apps) {
        if ($a.TieneDato) { $conDato = $conDato + 1 }
        if ($a.Candidata -ne '') { $cand = $cand + 1 }
    }
    $extra = ''
    if ($script:UsoDesde -ne '') { $extra = ' | mide desde ' + $script:UsoDesde }
    $form.Text = (T 'Marea - Optimizador de PC')
    $txtOcultas = ''
    if ($script:Ocultas -gt 0) { $txtOcultas = (TF ' ({0} ocultas del sistema)' $script:Ocultas) }
    $lblEstado.Text = (TF 'Listo: {0} apps que se pueden quitar{1}.' $script:Apps.Count $txtOcultas)
    $btnRefrescar.Enabled = $true
    $btnTamanos.Enabled = $true
    $btnAplicar.Enabled = $true
}

# ---------------------------------------------------------------------
#  Eventos
# ---------------------------------------------------------------------
$grid.add_CurrentCellDirtyStateChanged({
    try {
        if ($grid.IsCurrentCellDirty) {
            $grid.CommitEdit([System.Windows.Forms.DataGridViewDataErrorContexts]::Commit)
        }
    } catch { }
})

$grid.add_CellValueChanged({
    param($emisor, $ev)
    try {
        if ($ev.RowIndex -lt 0) { return }
        if ($ev.ColumnIndex -lt 0) { return }
        $r = $grid.Rows[$ev.RowIndex]
        if ($null -eq $r.Tag) { return }
        $col = $grid.Columns[$ev.ColumnIndex].Name
        if ($col -eq 'Borrar') {
            $marca = [bool]$r.Cells['Borrar'].Value
            $r.Tag.MarcarBorrar = $marca
            if ($marca) {
                $r.Tag.MarcarOptimizar = $false
                $r.Cells['Optimizar'].Value = $false
            }
            Pintar-Tabla
        } elseif ($col -eq 'Optimizar') {
            $marca = [bool]$r.Cells['Optimizar'].Value
            $r.Tag.MarcarOptimizar = $marca
            if ($marca) {
                $r.Tag.MarcarBorrar = $false
                $r.Cells['Borrar'].Value = $false
            }
            Pintar-Tabla
        }
    } catch { }
})

$grid.add_CellClick({
    param($emisor, $ev)
    try {
        if ($ev.RowIndex -lt 0) { return }
        if ($ev.ColumnIndex -lt 0) { return }
        $col = [string]$grid.Columns[$ev.ColumnIndex].Name
        if ($col -eq 'Flecha' -or $col -eq 'Icono' -or $col -eq 'Nombre') {
            Abrir-Detalle $grid.Rows[$ev.RowIndex]
        }
    } catch { }
})

$grid.add_CellDoubleClick({
    param($emisor, $ev)
    try {
        if ($ev.RowIndex -lt 0) { return }
        if ($ev.ColumnIndex -lt 0) { return }
        $col = [string]$grid.Columns[$ev.ColumnIndex].Name
        if ($col -eq 'Borrar' -or $col -eq 'Optimizar' -or $col -eq 'Flecha') { return }
        Abrir-Ficha $grid.Rows[$ev.RowIndex]
    } catch { }
})

$grid.add_CellMouseEnter({
    param($emisor, $ev)
    try {
        $mano = $false
        if ($ev.RowIndex -ge 0 -and $ev.ColumnIndex -ge 0) {
            $cn = [string]$grid.Columns[$ev.ColumnIndex].Name
            if ($cn -eq 'Flecha' -or $cn -eq 'Nombre' -or $cn -eq 'Icono') { $mano = $true }
        }
        if ($mano) { $grid.Cursor = [System.Windows.Forms.Cursors]::Hand }
        else { $grid.Cursor = [System.Windows.Forms.Cursors]::Default }
    } catch { }
})

$grid.add_ColumnHeaderMouseClick({
    param($emisor, $ev)
    try {
        if ($ev.ColumnIndex -lt 0) { return }
        $col = $grid.Columns[$ev.ColumnIndex].Name
        if ($col -ne 'Nombre' -and $col -ne 'Ram' -and $col -ne 'Disco' -and $col -ne 'Veces' -and $col -ne 'Ultima' -and $col -ne 'Candidata') { return }
        $nueva = 'Asc'
        if ($col -eq 'Ram' -or $col -eq 'Disco' -or $col -eq 'Veces') { $nueva = 'Desc' }
        if ($script:Orden -eq $col) {
            if ($script:Dir -eq 'Asc') { $nueva = 'Desc' } else { $nueva = 'Asc' }
        }
        Set-Orden $col $nueva
        $cmbOrden.SelectedIndex = -1
    } catch { }
})

$btnRefrescar.add_Click({
    Invoke-Refrescar
})

$btnRegistro.add_Click({
    try {
        $est = Get-EstadoRegistro
        if ($est.Activo) { $lblEstado.Text = Stop-Registro }
        else { $lblEstado.Text = Start-Registro }
        Actualizar-BotonRegistro
        Invoke-Refrescar
    } catch {
        $lblEstado.Text = ('Error: ' + $_.Exception.Message)
    }
})

$btnChequeo.add_Click({
    try {
        $btnChequeo.Enabled = $false
        [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::WaitCursor
        $lblEstado.Text = (T 'Revisando la PC...')
        [System.Windows.Forms.Application]::DoEvents()
        $texto = ((Invoke-Chequeo) -join "`r`n")
        [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::Default
        $btnChequeo.Enabled = $true
        $lblEstado.Text = (T 'Chequeo listo.')
        $script:Abierta = $null
        Pintar-Tabla
        $lblDetalleTitulo.Text = (T 'Chequeo de la PC')
        if ($script:ResumenChequeo -ne '') { $lblDetalleTexto.Text = $script:ResumenChequeo }
        else { $lblDetalleTexto.Text = 'No se pudo leer nada. Revise el detalle completo.' }
        Mostrar-Chequeo $texto
    } catch {
        [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::Default
        $btnChequeo.Enabled = $true
        [void][System.Windows.Forms.MessageBox]::Show(('El chequeo fallo: ' + $_.Exception.Message), 'Diagnóstico')
    }
})

$txtFiltro.add_TextChanged({
    $f = $txtFiltro.Text.Trim().ToLower()
    foreach ($r in $grid.Rows) {
        if ($null -eq $r.Tag) { continue }
        $n = ''
        try { $n = ([string]$r.Cells['Nombre'].Value).ToLower() } catch { $n = '' }
        if ($f -eq '') { $r.Visible = $true }
        elseif ($n.Contains($f)) { $r.Visible = $true }
        else { $r.Visible = $false }
    }
})

$cmbOrden.add_SelectedIndexChanged({
    try {
        $i = $cmbOrden.SelectedIndex
        if ($i -eq 0) { Set-Orden 'Uso' 'Desc' }
        elseif ($i -eq 1) { Set-Orden 'Ram' 'Desc' }
        elseif ($i -eq 2) { Set-Orden 'Disco' 'Desc' }
        elseif ($i -eq 3) { Set-Orden 'Nunca' 'Asc' }
        elseif ($i -eq 4) { Set-Orden 'Viejo' 'Desc' }
        elseif ($i -eq 5) { Set-Orden 'Nombre' 'Asc' }
    } catch { }
})

$btnTamanos.add_Click({
    $btnRefrescar.Enabled = $false
    $btnTamanos.Enabled = $false
    $btnAplicar.Enabled = $false
    [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::WaitCursor
    $cuenta = 0
    foreach ($a in $script:Apps) {
        if ($a.TamDisco -ge 0) { continue }
        $cuenta = $cuenta + 1
        $lblEstado.Text = ('Midiendo carpeta ' + $cuenta + ': ' + $a.Nombre)
        [System.Windows.Forms.Application]::DoEvents()
        $bytes = Get-TamanoCarpeta $a.CarpetaRaw
        if ($bytes -ge 0) {
            $a.TamDisco = $bytes
            $a.DiscoTxt = Format-Tamano $a.TamDisco
            Set-Nota $a
            foreach ($r in $grid.Rows) {
                if ($null -eq $r.Tag) { continue }
                if ([object]::ReferenceEquals($r.Tag, $a)) {
                    $r.Cells['Disco'].Value = [string]$a.DiscoTxt
                    $r.Cells['Nota'].Value = [string]$a.Nota
                    break
                }
            }
        }
    }
    [System.Windows.Forms.Cursor]::Current = [System.Windows.Forms.Cursors]::Default
    if ($cuenta -eq 0) { $lblEstado.Text = 'Todos los tamaños ya estaban medidos.' }
    else { $lblEstado.Text = (TF 'Listo: medi {0} carpeta(s).' $cuenta) }
    $btnRefrescar.Enabled = $true
    $btnTamanos.Enabled = $true
    $btnAplicar.Enabled = $true
})

$btnAplicar.add_Click({
    try {
        # --- 1. juntar lo marcado ---
        $plan = New-Object System.Collections.ArrayList
        foreach ($r in $grid.Rows) {
            if ($null -eq $r.Tag) { continue }
            $a = $r.Tag
            if ($a.Sistema) { continue }
            $borrar = $false
            $opt = $false
            try { $borrar = [bool]$r.Cells['Borrar'].Value } catch { $borrar = $false }
            try { $opt = [bool]$r.Cells['Optimizar'].Value } catch { $opt = $false }
            if ($borrar) {
                [void]$plan.Add((New-Object psobject -Property @{ Accion = 'Borrar'; App = $a }))
            } elseif ($opt -and -not $script:SoloBorrar) {
                [void]$plan.Add((New-Object psobject -Property @{ Accion = 'Optimizar'; App = $a }))
            }
        }
        if ($plan.Count -eq 0) {
            [void][System.Windows.Forms.MessageBox]::Show('No hay casillas marcadas. Marque Borrar u Optimizar en las filas que desee y pulse Aplicar.', 'Nada que hacer')
            return
        }

        $lineas = New-Object System.Collections.ArrayList
        foreach ($p in $plan) {
            if ($p.Accion -eq 'Borrar') { [void]$lineas.Add('BORRAR     ' + $p.App.Nombre) }
            else {
                $que = 'nada que hacer'
                if ($p.App.Optimizable) { $que = $p.App.Optimizable }
                [void]$lineas.Add('OPTIMIZAR  ' + $p.App.Nombre + '  (' + $que + ')')
            }
        }

        # --- 2. dialogo de confirmacion ---
        $dlg = New-Object System.Windows.Forms.Form
        $dlg.Text = (T 'Confirmar')
        $dlg.Size = New-Object System.Drawing.Size(680, 520)
        $dlg.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
        $dlg.Font = New-Object System.Drawing.Font('Segoe UI', 10)
        $dlg.MinimizeBox = $false
        $dlg.MaximizeBox = $false
        $dlg.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog

        $lbl1 = New-Object System.Windows.Forms.Label
        $lbl1.Text = ('Acciones a realizar: ' + $plan.Count + '. BORRAR desinstala y puede eliminar datos del programa.')
        $lbl1.Location = New-Object System.Drawing.Point(14, 14)
        $lbl1.AutoSize = $true

        $txtPlan = New-Object System.Windows.Forms.TextBox
        $txtPlan.Multiline = $true
        $txtPlan.ReadOnly = $true
        $txtPlan.ScrollBars = [System.Windows.Forms.ScrollBars]::Vertical
        $txtPlan.Location = New-Object System.Drawing.Point(14, 42)
        $txtPlan.Size = New-Object System.Drawing.Size(634, 300)
        $txtPlan.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left -bor [System.Windows.Forms.AnchorStyles]::Right
        $txtPlan.Font = New-Object System.Drawing.Font('Consolas', 9.5)
        $txtPlan.Text = ($lineas -join "`r`n")

        $lbl2 = New-Object System.Windows.Forms.Label
        $lbl2.Text = (T 'Para confirmar escribe SI en la casilla:')
        $lbl2.Location = New-Object System.Drawing.Point(14, 358)
        $lbl2.AutoSize = $true

        $txtSi = New-Object System.Windows.Forms.TextBox
        $txtSi.Location = New-Object System.Drawing.Point(300, 354)
        $txtSi.Width = 90
        $txtSi.CharacterCasing = [System.Windows.Forms.CharacterCasing]::Upper

        $btnOk = New-Object System.Windows.Forms.Button
        $btnOk.Text = (T 'Aplicar ahora')
        $btnOk.Location = New-Object System.Drawing.Point(430, 412)
        $btnOk.Size = New-Object System.Drawing.Size(130, 34)
        $btnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK
        $btnOk.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right

        $btnNo = New-Object System.Windows.Forms.Button
        $btnNo.Text = (T 'Cancelar')
        $btnNo.Location = New-Object System.Drawing.Point(570, 412)
        $btnNo.Size = New-Object System.Drawing.Size(90, 34)
        $btnNo.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
        $btnNo.Anchor = [System.Windows.Forms.AnchorStyles]::Bottom -bor [System.Windows.Forms.AnchorStyles]::Right

        $dlg.AcceptButton = $btnOk
        $dlg.CancelButton = $btnNo
        $dlg.Controls.Add($lbl1)
        $dlg.Controls.Add($txtPlan)
        Add-BarraTextoEn $dlg $txtPlan (14 + 634 - 21) 42 300
        $dlg.Controls.Add($lbl2)
        $dlg.Controls.Add($txtSi)
        $dlg.Controls.Add($btnOk)
        $dlg.Controls.Add($btnNo)
        Set-TemaDialogo $dlg

        $resp = $dlg.ShowDialog($form)
        $textoSi = $txtSi.Text
        $dlg.Dispose()

        if ($resp -ne [System.Windows.Forms.DialogResult]::OK) { return }

        $siOk = $false
        $t = ''
        if ($null -ne $textoSi) { $t = $textoSi.Trim().ToUpper() }
        if ($t -eq 'SI') { $siOk = $true }
        if ($t -eq ('S' + [char]0xCD)) { $siOk = $true }
        if (-not $siOk) {
            [void][System.Windows.Forms.MessageBox]::Show('No se escribió SI. No se realizó ningún cambio.', 'Cancelado')
            return
        }

        # --- 3. punto de restauracion si se va a desinstalar ---
        $hayBorrar = @($plan | Where-Object { $_.Accion -eq 'Borrar' }).Count -gt 0
        if ($hayBorrar -and -not (Confirmar-PuntoRestauracion 'antes de desinstalar programas' $lblEstado)) { return }

        # --- 4. ejecutar ---
        $hechas = New-Object System.Collections.ArrayList
        $fallas = New-Object System.Collections.ArrayList
        $saltadas = New-Object System.Collections.ArrayList
        $btnRefrescar.Enabled = $false
        $btnTamanos.Enabled = $false
        $n = 0
        foreach ($p in $plan) {
            $n = $n + 1
            $lblEstado.Text = ('Aplicando ' + $n + ' de ' + $plan.Count + ': ' + $p.App.Nombre)
            [System.Windows.Forms.Application]::DoEvents()
            try {
                if (Get-EsSistema $p.App) {
                    [void]$saltadas.Add($p.App.Nombre + ': es del sistema o de Windows, no se toco')
                } elseif ($p.Accion -eq 'Borrar') {
                    $extra = Remove-AppSeleccionada $p.App
                    [void]$hechas.Add('BORRADA    ' + $p.App.Nombre + $extra)
                } else {
                    $extra = Optimize-AppSeleccionada $p.App
                    [void]$hechas.Add('OPTIMIZADA ' + $p.App.Nombre + $extra)
                }
            } catch {
                [void]$fallas.Add($p.App.Nombre + ': ' + $_.Exception.Message)
            }
        }

        # --- 4. resumen ---
        $txt = ''
        if ($hechas.Count -gt 0) {
            $txt = $txt + 'HECHO' + "`r`n"
            foreach ($h in $hechas) { $txt = $txt + '  - ' + $h + "`r`n" }
            $txt = $txt + "`r`n"
        }
        if ($saltadas.Count -gt 0) {
            $txt = $txt + 'SALTADAS (no se tocaron)' + "`r`n"
            foreach ($sa in $saltadas) { $txt = $txt + '  - ' + $sa + "`r`n" }
            $txt = $txt + "`r`n"
        }
        if ($fallas.Count -gt 0) {
            $txt = $txt + 'FALLO' + "`r`n"
            foreach ($f in $fallas) { $txt = $txt + '  - ' + $f + "`r`n" }
            $txt = $txt + "`r`n"
        }
        if ($txt.Trim() -eq '') { $txt = (T 'No se hizo nada.') }
        if (-not $esAdmin) {
            $txt = $txt + 'Nota: la ventana corre sin permisos de administrador. Si algo pedia permisos, Windows lo habra pedido aparte o lo habra rechazado.' + "`r`n"
        }

        $res = New-Object System.Windows.Forms.Form
        $res.Text = (T 'Resumen')
        $res.Size = New-Object System.Drawing.Size(720, 500)
        $res.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterParent
        $res.Font = New-Object System.Drawing.Font('Segoe UI', 10)
        $res.MinimizeBox = $false
        $txtRes = New-Object System.Windows.Forms.TextBox
        $txtRes.Multiline = $true
        $txtRes.ReadOnly = $true
        $txtRes.ScrollBars = [System.Windows.Forms.ScrollBars]::Vertical
        $txtRes.Dock = [System.Windows.Forms.DockStyle]::Fill
        $txtRes.Font = New-Object System.Drawing.Font('Consolas', 9.5)
        $txtRes.Text = $txt
        $tablaRes = New-Object System.Windows.Forms.TableLayoutPanel
        $tablaRes.Dock = [System.Windows.Forms.DockStyle]::Fill
        $tablaRes.ColumnCount = 1
        $tablaRes.RowCount = 2
        $csr = New-Object System.Windows.Forms.ColumnStyle
        $csr.SizeType = [System.Windows.Forms.SizeType]::Percent
        $csr.Width = 100
        [void]$tablaRes.ColumnStyles.Add($csr)
        $rr1 = New-Object System.Windows.Forms.RowStyle
        $rr1.SizeType = [System.Windows.Forms.SizeType]::Percent
        $rr1.Height = 100
        [void]$tablaRes.RowStyles.Add($rr1)
        $rr2 = New-Object System.Windows.Forms.RowStyle
        $rr2.SizeType = [System.Windows.Forms.SizeType]::Absolute
        $rr2.Height = 56
        [void]$tablaRes.RowStyles.Add($rr2)
        $panelRes = New-Object System.Windows.Forms.Panel
        $panelRes.Dock = [System.Windows.Forms.DockStyle]::Fill
        $btnCerrar = New-Object System.Windows.Forms.Button
        $btnCerrar.Text = (T 'Cerrar')
        $btnCerrar.Size = New-Object System.Drawing.Size(100, 34)
        $btnCerrar.Location = New-Object System.Drawing.Point(590, 12)
        $btnCerrar.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Right
        $btnCerrar.DialogResult = [System.Windows.Forms.DialogResult]::OK
        $panelRes.Width = 706
        $btnCerrar.Left = 590
        $panelRes.Controls.Add($btnCerrar)
        $res.AcceptButton = $btnCerrar
        $res.CancelButton = $btnCerrar
        Add-TextoEnCaja $tablaRes $txtRes 0 0
        [void]$tablaRes.Controls.Add($panelRes, 0, 1)
        $res.Controls.Add($tablaRes)
        Set-TemaDialogo $res
        [void]$res.ShowDialog($form)
        $res.Dispose()

        $lblEstado.Text = (T 'Listo.')
        Invoke-Refrescar
    } finally {
        $btnAplicar.Enabled = $true
        $btnRefrescar.Enabled = $true
        $btnTamanos.Enabled = $true
    }
})

$btnSalir.add_Click({
    $form.Close()
})

function Traducir-Controles {
    param($C)
    if ($null -eq $C) { return }
    try {
        $tx = [string]$C.Text
        if (-not [string]::IsNullOrEmpty($tx) -and $script:TR.ContainsKey($tx)) { $C.Text = (T $tx) }
    } catch { }
    try {
        if ($C.HasChildren) { foreach ($h in $C.Controls) { Traducir-Controles $h } }
    } catch { }
}

function Ajustar-FuenteCJK {
    param($C)
    if ($null -eq $C) { return }
    try {
        $fam = ''
        try { $fam = [string]$C.Font.FontFamily.Name } catch { $fam = '' }
        $esIcono = ($fam -eq 'Segoe MDL2 Assets' -or $fam -eq 'Segoe Fluent Icons' -or $fam -eq 'Segoe UI Symbol')
        if (-not $esIcono) {
            if ($C -is [System.Windows.Forms.Label] -or $C -is [System.Windows.Forms.Button] -or $C -is [System.Windows.Forms.CheckBox] -or $C -is [System.Windows.Forms.ComboBox] -or $C -is [System.Windows.Forms.TextBox]) {
                $f = $C.Font
                if ($null -ne $f) { $C.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', $f.Size, $f.Style) }
            }
        }
    } catch { }
    try {
        if ($C.HasChildren) { foreach ($h in $C.Controls) { Ajustar-FuenteCJK $h } }
    } catch { }
}

function Traducir-Combos {
    param($C)
    if ($null -eq $C) { return }
    try {
        if ($C -is [System.Windows.Forms.ComboBox]) {
            $marca = ''
            try { $marca = [string]$C.Tag } catch { $marca = '' }
            if ($marca -ne 'idioma') {
                for ($i = 0; $i -lt $C.Items.Count; $i++) {
                    $it = [string]$C.Items[$i]
                    if ($script:TR.ContainsKey($it)) { $C.Items[$i] = (T $it) }
                }
            }
        }
    } catch { }
    try {
        if ($C.HasChildren) { foreach ($h in $C.Controls) { Traducir-Combos $h } }
    } catch { }
}

function Traducir-Todo {
    if ($script:Idioma -eq 'es') { return }
    Traducir-Controles $form
    foreach ($g in @($grid, $script:gridUpOfertas, $script:gridDrivers, $script:gridBoost, $script:gridMem, $script:gridJuegos)) {
        if ($null -eq $g) { continue }
        foreach ($c in $g.Columns) {
            $h = [string]$c.HeaderText
            if ($script:TR.ContainsKey($h)) { $c.HeaderText = (T $h) }
        }
    }
    Traducir-Combos $form
    Sincronizar-Desplegables
    if ($script:Idioma -eq 'zh') { Ajustar-FuenteCJK $form }
}

Aplicar-Tema
Traducir-Todo

$form.add_FormClosing({ try { Terminar-ModoJuego } catch { } })
$form.add_Shown({
    try {
        $area = [System.Windows.Forms.Screen]::FromControl($form).WorkingArea
        if ($form.WindowState -eq [System.Windows.Forms.FormWindowState]::Normal -and ($form.Width -gt $area.Width -or $form.Height -gt $area.Height -or $form.Left -lt $area.Left -or $form.Top -lt $area.Top)) {
            $an = [Math]::Min($form.Width, $area.Width)
            $al = [Math]::Min($form.Height, $area.Height)
            $form.MinimumSize = New-Object System.Drawing.Size([Math]::Min($an, $form.MinimumSize.Width), [Math]::Min($al, $form.MinimumSize.Height))
            $form.Bounds = New-Object System.Drawing.Rectangle(($area.Left + [int](($area.Width - $an) / 2)), ($area.Top + [int](($area.Height - $al) / 2)), $an, $al)
        }
    } catch { }
    Hide-Consola
    New-AccesoDirecto
    Aplicar-IconoVentana
    Aplicar-BarraTitulo
    $ini = [string]$script:PestanaApp
    if (@('home','update','drivers','boost','tools','games') -notcontains $ini) { $ini = 'home' }
    Mostrar-Vista $ini
    Iniciar-Animaciones
    Iniciar-RefrescoAuto
    Actualizar-BotonAdmin
    $form.add_Activated({
        Aplicar-IconoVentana -SoloMensaje
        if (-not $script:BarraPropia) { [void](Aplicar-BarraOscura) }
    })
    Invoke-Refrescar
})

[void]$form.ShowDialog()
try {
    if ($null -ne $script:TrayAviso) { $script:TrayAviso.Visible = $false; $script:TrayAviso.Dispose() }
} catch { }
try { $form.Dispose() } catch { }
