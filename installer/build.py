"""Compila Marea.exe y el instalador. Uso: python build.py  (necesita: pip install ziglang)"""
import os, subprocess, sys

AQUI = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(AQUI, '..', 'src', 'Marea.ps1')
SALIDA = os.path.join(AQUI, '..', 'dist')
os.makedirs(SALIDA, exist_ok=True)
os.chdir(AQUI)

def zig(*args):
    subprocess.run([sys.executable, '-m', 'ziglang', *args], check=True)

def arreglo(nombre, datos):
    return 'static const unsigned char %s[] = {%s};\n' % (nombre, ','.join(map(str, datos)))

ps1 = open(SRC, 'rb').read()
ico = open('marea.ico', 'rb').read()
open('datos.h', 'w').write(arreglo('programa', ps1) + arreglo('icono', ico))

zig('rc', 'marea.rc', 'marea.res')
zig('cc', '-target', 'x86_64-windows-gnu', '-O2', '-municode', 'marea.c', 'marea.res',
    '-o', 'Marea.exe', '-Wl,--subsystem,windows', '-luser32', '-lshell32', '-ladvapi32')

open('carga.h', 'w').write(arreglo('marea_exe', open('Marea.exe', 'rb').read()))
zig('rc', 'setup.rc', 'setup.res')
zig('cc', '-target', 'x86_64-windows-gnu', '-O2', '-municode', '-D_WIN32_WINNT=0x0601', 'setup.c', 'setup.res',
    '-o', os.path.join(SALIDA, 'Instalar Marea.exe'), '-Wl,--subsystem,windows',
    '-luser32', '-lshell32', '-ladvapi32', '-lole32', '-luuid', '-lcomctl32')

for temporal in ('datos.h', 'carga.h', 'marea.res', 'setup.res', 'Marea.exe', 'Marea.pdb'):
    if os.path.exists(temporal):
        os.remove(temporal)
print('Listo:', os.path.join(SALIDA, 'Instalar Marea.exe'))
