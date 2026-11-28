# Parte 1: Pasaje a modo protegido

Resolución de los **24 puntos** de [la consigna](../01_modo_protegido.md), incluyendo sus tres secciones: GDT, transición y pantalla.

## Archivos implementados

| Archivo | Cambios |
| --- | --- |
| [defines.h](../src/defines.h) | Selectores, tipos de descriptor y tamaños de los segmentos. |
| [gdt.c](../src/gdt.c) | Cuatro segmentos flat y un segmento de video, además del descriptor nulo. |
| [kernel.asm](../src/kernel.asm) | Inicialización en modo real, A20, GDTR, CR0, salto far, segmentos de datos, pila y llamada a C. |
| [screen.c](../src/screen.c) | Limpieza de las 4000 celdas y diseño de bienvenida. |

Las partes de interrupciones, paginación y tareas conservan sus pendientes. El kernel termina en el ciclo infinito provisto, con interrupciones deshabilitadas.

## Primera sección: GDT

### 1. Modo real y modo protegido

En modo real, el entorno inicial es compatible con el 8086: segmentos de 64 KiB y dirección calculada como `segmento * 16 + desplazamiento`. El espacio tradicional es de 1 MiB; con A20 habilitada ciertas combinaciones de segmento y desplazamiento permiten superar ese límite. No hay aislamiento por niveles de privilegio ni paginación.

En modo protegido los registros de segmento contienen selectores de descriptores. El procesador verifica permisos y límites, y permite usar niveles de privilegio y paginación. En este TP se configura código de 32 bits; activar PE por sí solo no determina el tamaño del código ni activa paginación.

### 2. Por qué cambiar de modo

Un sistema operativo podría permanecer en modo real, pero tendría restricciones de direccionamiento y carecería del aislamiento de memoria y privilegios necesario para ejecutar aplicaciones con protección del kernel. El TP usa modo protegido para preparar ese soporte; la protección de páginas se agregará posteriormente.

### 3. GDT y formato de un descriptor

La GDT es una tabla global de descriptores; cada entrada usada aquí ocupa ocho bytes. El registro GDTR indica dónde comienza y cuál es su último byte válido.

Los bits de un descriptor de código/datos, numerados sobre sus 64 bits, son:

| Bits | Campo | Función |
| --- | --- | --- |
| 0–15 | Limit[15:0] | Parte baja del límite. |
| 16–31 | Base[15:0] | Parte baja de la base lineal. |
| 32–39 | Base[23:16] | Parte intermedia de la base. |
| 40–43 | Type | Tipo y permisos; incluye el bit de acceso. |
| 44 | S | 1 para código/datos; 0 para descriptores de sistema. |
| 45–46 | DPL | Privilegio del descriptor, de 0 a 3. |
| 47 | P | Segmento presente. |
| 48–51 | Limit[19:16] | Parte alta del límite. |
| 52 | AVL | Bit disponible para el software. |
| 53 | L | Código de 64 bits; aquí vale 0. |
| 54 | D/B | Tamaño predeterminado de código o pila; aquí vale 1 para 32 bits. |
| 55 | G | Granularidad: bytes si vale 0, bloques de 4 KiB si vale 1. |
| 56–63 | Base[31:24] | Parte alta de la base. |

El límite es inclusivo. Con `G=1`, el último desplazamiento válido es `(Limit << 12) | 0xFFF`. La estructura de `gdt.h` reproduce estos campos; por ejemplo, `p : 1` reserva un solo bit.

### 4. Tipo de código de ejecución y lectura

`Type = 1010b = 0xA`: ejecutable, no conforming, legible y con el bit accessed inicialmente en cero. En el byte de acceso esos son los bits 3 a 0; corresponden a los bits 11 a 8 si se numera la mitad superior del descriptor como en la consigna.

Datos de lectura/escritura usa `0010b = 0x2`: datos, expansión hacia arriba, escritura habilitada y accessed inicialmente cero.

### 5. Los cuatro segmentos de 817 MiB

El cálculo exacto es:

```text
Tamaño             = 817 * 1024 * 1024 = 0x33100000 bytes
Último byte        = 0x330FFFFF
Granularidad       = 4096 bytes (G=1)
Límite codificado  = tamaño / 4096 - 1 = 0x330FF
Limit[15:0]        = 0x30FF
Limit[19:16]       = 0x3
```

| Segmento | Base | Limit | Type | S | DPL | P | AVL | L | D/B | G |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Código kernel | 0 | 0x330FF | 0xA | 1 | 0 | 1 | 0 | 0 | 1 | 1 |
| Código usuario | 0 | 0x330FF | 0xA | 1 | 3 | 1 | 0 | 0 | 1 | 1 |
| Datos kernel | 0 | 0x330FF | 0x2 | 1 | 0 | 1 | 0 | 0 | 1 | 1 |
| Datos usuario | 0 | 0x330FF | 0x2 | 1 | 3 | 1 | 0 | 0 | 1 | 1 |

Son segmentos solapados con base cero: cubren el mismo rango lineal. Definirlos no instala RAM física. En esta etapa, sin paginación, la dirección lineal coincide con la física.

### 6. `gdt` y `GDT_DESC`

`gdt` es un arreglo de `gdt_entry_t`, con `GDT_COUNT=35` entradas. Su primera entrada es nula. Los índices 1 a 5 contienen los segmentos implementados y las entradas restantes quedan en cero para las próximas partes.

`GDT_DESC` es un pseudodescriptor de seis bytes, formado por un límite de 16 bits y una base de 32 bits. No es una entrada de la tabla. Las declaraciones `extern` de `gdt.h` permiten referirse a las variables definidas en `gdt.c`.

### 7. Selectores y macros

Un selector tiene 16 bits: índice en los bits 15–3, TI en el bit 2 y RPL en los bits 1–0. Aquí TI=0 elige la GDT. RPL representa el privilegio solicitado y DPL pertenece al descriptor.

| Selector | Expresión | Valor |
| --- | --- | --- |
| Código kernel | `GDT_IDX_CODE_0 << 3` | 0x08 |
| Código usuario | `(GDT_IDX_CODE_3 << 3) \| 3` | 0x13 |
| Datos kernel | `GDT_IDX_DATA_0 << 3` | 0x18 |
| Datos usuario | `(GDT_IDX_DATA_3 << 3) \| 3` | 0x23 |
| Video kernel | `GDT_OFF_VIDEO` | 0x28 |

El desplazamiento multiplica el índice por ocho. Las macros `GDT_BASE_*` y `GDT_LIMIT_*` separan base y límite en los campos del descriptor. `GDT_LIMIT_4KIB` recibe un tamaño múltiplo de 4096 y devuelve el límite codificado; `GDT_LIMIT_BYTES` resta uno al tamaño en bytes.

### 8. Implementación de la tabla

`gdt.c` usa inicializadores por índice y las macros de `defines.h`. Antes de cargar segmentos, los descriptores completos tienen estos valores de 64 bits; en memoria sus bytes se almacenan en little endian:

```text
Nulo:           0x0000000000000000
Código kernel:  0x00C39A00000030FF
Código usuario: 0x00C3FA00000030FF
Datos kernel:   0x00C39200000030FF
Datos usuario:  0x00C3F200000030FF
Video kernel:   0x0040920B80001F3F
```

El procesador puede poner accessed en uno al usar un segmento: por ejemplo, el tipo de datos puede pasar de `0x2` a `0x3`.

### 9. Preparación en modo real y A20

`start` ejecuta `cli`, inicializa `DS`, `ES` y `SS` en cero, prepara una pila temporal en `0x1200` que crece hacia direcciones inferiores al kernel y limpia DF con `cld`. Así las macros y las llamadas no dependen de la pila del bootloader.

Se configura video de 80×50 mediante BIOS y se imprime el mensaje de modo real con `print_text_rm`. Luego se llama a `A20_enable` y a `A20_check`. Si la comprobación devuelve cero, el kernel queda detenido.

A20 es la línea de dirección de índice 20. Al habilitarla se evita el alias de direcciones que difieren en ese bit, necesario para usar correctamente memoria por encima del primer MiB.

`cli` limpia IF e impide interrupciones externas enmascarables; no bloquea excepciones ni NMI. Las llamadas explícitas `int 10h` siguen funcionando con IF=0. Se vuelve a ejecutar `cli` después de los servicios BIOS.

### 10. Qué hace `LGDT`

`lgdt [GDT_DESC]` carga en GDTR la base y el límite almacenados en ese pseudodescriptor. No copia la tabla ni recarga los registros de segmento.

La inicialización estática está al final de `gdt.c`:

```c
gdt_descriptor_t GDT_DESC = {sizeof(gdt) - 1, (uint32_t)&gdt};
```

La tabla mide `35 * 8 = 280` bytes, por lo que el límite del GDTR vale `279 = 0x117`.

### 11. Carga de la GDT

Se declara `extern GDT_DESC` en NASM y se ejecuta `lgdt [GDT_DESC]` con `DS=0`. La etiqueta `gdt_cargada` marca la instrucción siguiente, antes de modificar CR0.

### 12. Comprobación antes del cambio de modo

Desde `src/`, ejecutar `make gdb` y luego:

```gdb
hbreak gdt_cargada
continue
monitor info registers
info gdt
x/48bx &gdt
```

Se usa un breakpoint de hardware para no insertar una instrucción `int3` cuando todavía no hay una IDT configurada para modo protegido. En este punto `CR0.PE=0`, A20=1 y GDTR debe apuntar a `gdt`, con límite `0x117`.

## Segunda sección: transición

### 13–14. CR0 y activación de PE

El bit 0 de CR0 es PE. Se conserva el resto del registro mediante un registro general:

```asm
mov eax, cr0
or eax, 1
mov cr0, eax
```

No existe una forma `or cr0, 1`. El bit PG permanece apagado: no se habilita paginación en esta parte.

### 15. Salto far

```asm
jmp CS_RING_0_SEL:modo_protegido
```

El salto carga `CS=0x08` y su descriptor de código, cuyo D=1 establece instrucciones de 32 bits por defecto. `BITS 32` le indica a NASM cómo codificar el bloque siguiente; no cambia por sí mismo el modo del procesador.

### 16. Registros de segmento

En `modo_protegido` se carga `AX=0x18` y se copia a `DS`, `ES`, `GS`, `FS` y `SS`. Estos registros pasan a referir al segmento de datos de nivel 0. No se puede usar un inmediato directamente como operando de `mov ds`.

### 17. Pila del kernel

`ESP=EBP=0x25000`. La pila crece hacia direcciones menores; el primer `push` de 32 bits escribe en `0x24FFC`. EBP se inicializa en el mismo punto que ESP para establecer una referencia inicial. Se limpia DF antes de llamar a C.

### 18. Bienvenida en modo protegido

`print_text_pm` escribe el mensaje en la fila 4. La etiqueta `bienvenida_pm_lista` está inmediatamente después de la macro y antes de `call screen_draw_layout`, por lo que permite observar el mensaje antes de que el diseño limpie la pantalla:

```gdb
delete breakpoints
hbreak bienvenida_pm_lista
continue
info registers
```

### 19. Registros esperados

En `bienvenida_pm_lista` se debe observar:

| Estado | Valor |
| --- | --- |
| CR0.PE | 1 |
| CR0.PG | 0 |
| CS | 0x08 |
| DS, ES, FS, GS, SS | 0x18 |
| ESP y EBP | 0x25000 |
| EFLAGS.IF | 0 |
| A20 | 1 |
| GDTR.limit | 0x117 |
| Base de segmentos flat | 0 |
| Límite efectivo flat | 0x330FFFFF |

Para consultar el estado extendido del emulador desde GDB se usa `monitor info registers`; `info registers` muestra los registros que expone el stub de depuración.

### 20. Inspección de la GDT

`info gdt` es un comando definido por el script provisto `orga2.py`, que el target `make gdb` carga automáticamente. En una sesión manual se puede cargar con `source orga2.py` desde `src/`.

La tabla debe mostrar cinco entradas presentes: código y datos de niveles 0 y 3, y video de nivel 0. El comando omite por defecto las entradas no presentes, incluido el descriptor nulo.

## Tercera sección: pantalla

### 21. Segmento de video

El buffer tiene `50 * 80 * 2 = 8000 = 0x1F40` bytes. El descriptor usa base `0xB8000`, límite inclusivo `0x1F3F`, G=0, Type=0x2, S=1, DPL=0, P=1, AVL=0, L=0 y D/B=1. Abarca las direcciones `0xB8000` a `0xB9F3F`.

Su selector `0x28` requiere privilegios de kernel. Esto protege el uso de **ese descriptor**, pero los segmentos flat de usuario también abarcan la memoria de video. Por eso esta etapa todavía no impide acceder a esa región mediante otros segmentos; el aislamiento efectivo requerirá paginación.

### 22. `screen_draw_box` y `ca`

`screen_draw_box` rellena un rectángulo de caracteres y atributos, empezando en `(fInit, cInit)` y recorriendo `fSize` filas y `cSize` columnas. El llamador debe proporcionar un rectángulo dentro de la pantalla.

`ca` tiene dos campos de un byte: `c` representa el carácter y `a` sus atributos. Ocupa dos bytes. El puntero `ca (*p)[VIDEO_COLS]` interpreta `VIDEO` como una matriz de filas de 80 celdas. Por tanto, `p[f][c]` corresponde a `0xB8000 + 2 * (f * 80 + c)`.

Estas rutinas acceden con el segmento de datos flat y la dirección absoluta del buffer; no cargan el selector de video.

### 23. Diseño implementado

`screen_draw_layout` limpia las 50 filas, dibuja un encabezado y un pie azules e imprime el título del TP, el estado de inicialización y la dirección de la pila. Se usa el nombre del trabajo, permitido por la consigna, sin inventar integrantes.

El kernel llama a esta función con segmentos y pila inicializados. La etiqueta `pantalla_lista` permite detenerse cuando la función retorna:

```gdb
delete breakpoints
hbreak pantalla_lista
continue
x/160bx 0xb8000
```

### 24. Repaso del arranque

El bootloader carga el kernel en `0x1200`. El kernel prepara sus segmentos y pila temporal, configura video e imprime usando modo real, habilita A20 y carga GDTR. Luego activa PE, hace el salto far, carga los segmentos de datos y la pila definitiva, imprime la bienvenida y llama a C para dibujar la pantalla.

Los puntos centrales son distinguir una entrada de GDT de su pseudodescriptor, un selector de una dirección y el límite codificado del límite efectivo. Además, activar PE no recarga automáticamente los segmentos, y declarar segmentos de usuario solapados no aísla su memoria.

## Validación realizada

Se ejecutó `make -C src image` y se generó la imagen de arranque correctamente. Aparecieron advertencias del código provisto sobre comparación de signos en `sched.c` y ausencia de `.note.GNU-stack` en `isr.o`.

Se arrancó esa imagen con QEMU y se usaron breakpoints de hardware y comprobaciones desde GDB para verificar:

- Los bytes exactos de los seis descriptores, antes de activar PE.
- Base de GDTR igual a `&gdt` y límite `0x117`.
- PE=0 antes del cambio y PE=1 después; PG=0 e IF=0.
- A20 habilitada, CS=0x08 y los cinco selectores de datos en 0x18.
- ESP y EBP en 0x25000; pila balanceada tras retornar de C.
- El texto de bienvenida en la fila 4 antes de limpiar la pantalla.
- Título, pie en la fila 49 y atributos de fondo de las 4000 celdas.
- La salida de `info gdt`, con las cinco entradas presentes y sus permisos.

En esa compilación QEMU informó `GDT=00005020 00000117` y `CR0=00000011` al terminar. La base de GDT puede cambiar al modificar o recompilar el programa; debe compararse con `&gdt`.

Para generar la imagen nuevamente desde la raíz:

```sh
make -C src image
```

Para verla y depurar, ejecutar `make gdb` desde `src/`, establecer uno de los breakpoints anteriores y usar `continue`. El target `qemu` arranca con `-S`, por lo que inicialmente la CPU está pausada.

## Referencias

- [Intel SDM, volumen 3A](https://cdrdv2.intel.com/v1/dl/getContent/671190): secciones 2.2, 2.5, 3.2.1, 3.4.2 y 3.4.5; transición a modo protegido en 9.9.1 de la edición citada por la consigna. La numeración puede variar entre ediciones.
- [Intel SDM, volumen 2A](https://cdrdv2.intel.com/v1/dl/getContent/671199): instrucciones CLI, JMP y LGDT.
- [Consigna y material provisto](../01_modo_protegido.md), junto con `print.mac`, `a20.asm` y `orga2.py` del repositorio.
