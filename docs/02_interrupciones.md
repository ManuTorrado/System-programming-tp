# Parte 2: Interrupciones

Resolución de [la consigna de interrupciones](../02_interrupciones.md), continuando el kernel de la [parte 1](01_modo_protegido.md). Se mantienen los comentarios originales, incluidos los `COMPLETAR`; se activan y completan las plantillas de la IDT.

## Archivos implementados

| Archivo | Implementación |
| --- | --- |
| [idt.h](../src/idt.h) | Tipo de interrupt gate de 32 bits. |
| [idt.c](../src/idt.c) | Macros para DPL 0 y 3; inicialización de excepciones, IRQ y syscalls. |
| [pic.c](../src/pic.c) | Inicialización y remapeo de ambos PIC; máscaras para reloj y teclado. |
| [isr.asm](../src/isr.asm) | Atención del reloj, teclado y syscalls 88 y 98. |
| [kernel.asm](../src/kernel.asm) | Carga de IDTR, configuración de PIC, `sti`, pruebas de syscalls y espera de IRQ. |

`isr.h` ya declara todos los handlers necesarios. Se reutilizan los selectores de `defines.h`, el procesamiento de teclado y las rutinas de diagnóstico provistas. Paginación, ejecución de tareas y servicios definitivos quedan para las siguientes partes.

## Primera sección: definición de la IDT

### 1.a. Campos de las entradas

`idt` contiene 256 entradas de ocho bytes. Cada vector selecciona la entrada de ese índice; por ejemplo, el vector 32 usa `idt[32]`. `IDT_DESC` es un pseudodescriptor de seis bytes, con la base de la tabla y su límite inclusivo: `256 * 8 - 1 = 2047 = 0x7FF`.

Una entrada de interrupt gate de 32 bits se organiza así:

| Bits | Campo en `idt_entry_t` | Significado |
| --- | --- | --- |
| 0–15 | `offset_15_0` | Parte baja de la dirección de la ISR. |
| 16–31 | `segsel` | Selector del segmento de código donde se ejecuta la ISR. |
| 32–36 | `reserved` | Cero. |
| 37–39 | `should_be_zero` | Cero. |
| 40–44 | `type` | Tipo de puerta y bit de sistema; se usa `01110b`. |
| 45–46 | `dpl` | Privilegio necesario para invocarla mediante `int n`. |
| 47 | `present` | Uno cuando la entrada es válida. |
| 48–63 | `offset_31_16` | Parte alta de la dirección de la ISR. |

Las macros toman `&_isr##numero`, donde `##` concatena tokens de C. `IDT_ENTRY0(32)` obtiene la dirección de `_isr32`, divide sus 32 bits usando `LOW_16_BITS` y `HIGH_16_BITS` y construye la entrada. Los campos omitidos del inicializador quedan en cero.

El offset es relativo al segmento de código. Como su base es cero, coincide con la dirección lineal del handler.

### 1.b. Interrupt gate de nivel 0

`IDT_ENTRY0` usa:

```text
segsel  = GDT_CODE_0_SEL = 0x08
 type   = INTERRUPT_GATE_TYPE = 0x0E
 dpl    = 0
 present = 1
```

El byte de atributos resultante es `10001110b = 0x8E`: presente, DPL 0, descriptor de sistema e interrupt gate de 32 bits. El tamaño de puerta está codificado en el tipo `0xE`.

El campo `attr` mencionado por la guía no existe como miembro único en esta versión de la estructura: aquí está descompuesto en `type`, `dpl` y `present`.

### 1.c. Interrupt gate invocable desde nivel 3

`IDT_ENTRY3` mantiene el selector de **código de kernel** y cambia solamente `dpl` a 3. Su byte de atributos es `11101110b = 0xEE`.

El DPL de la puerta permite invocarla desde usuario; el segmento destino determina que el handler se ejecute en ring 0. Usar `GDT_CODE_3_SEL` como destino no implementaría el servicio de kernel solicitado. La comprobación del DPL de la puerta aplica a `int n`; las IRQ y excepciones de CPU no se habilitan o bloquean por ese DPL.

### 2. Reloj y teclado

Se inicializan `IDT_ENTRY0(32)` e `IDT_ENTRY0(33)`. Corresponden a IRQ0 e IRQ1 después del remapeo del PIC maestro a `0x20`.

Se usa la macro de nivel 0 porque son interrupciones externas atendidas por el kernel. No hace falta habilitar su invocación por software desde usuario.

### 3. Syscalls 88 y 98

Se inicializan `IDT_ENTRY3(88)` e `IDT_ENTRY3(98)`. Son números **decimales**:

| Vector decimal | Vector hexadecimal | Resultado temporal |
| --- | --- | --- |
| 88 | 0x58 | EAX = 0x58 |
| 98 | 0x62 | EAX = 0x62 |

El comentario original de `kernel.asm` menciona 88 y **89**. Se conserva ese comentario, pero la implementación sigue la consigna y las declaraciones de `isr.h`, que indican **88 y 98**. `int 0x88` sería otro vector y no sirve para esta prueba.

Las puertas quedan preparadas con DPL 3. En esta parte se prueban desde ring 0: todavía no hay tareas de usuario ni TSS configurada para realizar el cambio de pila al entrar desde ring 3.

### 4. Inicialización y carga

Con IF todavía en cero, el kernel ejecuta:

```asm
call idt_init
lidt [IDT_DESC]
```

`idt_init` escribe los descriptores en memoria y `lidt` carga base y límite en IDTR. Se cargan las excepciones 0–20 del esqueleto provisto, las IRQ 32 y 33 y las syscalls 88 y 98; las otras entradas permanecen no presentes.

La etiqueta `idt_cargada` marca el punto posterior a `lidt`, antes de configurar los PIC.

## Segunda sección: rutinas de atención

### 1. Inicialización de los PIC

`pic_reset` envía estas palabras de configuración:

| Palabra | PIC maestro | PIC esclavo | Función |
| --- | --- | --- | --- |
| ICW1 | Puerto 0x20 ← 0x11 | Puerto 0xA0 ← 0x11 | Inicialización por flancos, cascada y presencia de ICW4. |
| ICW2 | Puerto 0x21 ← 0x20 | Puerto 0xA1 ← 0x28 | Vectores base 32 y 40. |
| ICW3 | Puerto 0x21 ← 0x04 | Puerto 0xA1 ← 0x02 | Esclavo conectado a IRQ2 del maestro. |
| ICW4 | Puerto 0x21 ← 0x01 | Puerto 0xA1 ← 0x01 | Modo 8086, sin EOI automático. |

El remapeo separa las IRQ de los vectores 0–31 reservados para excepciones del procesador. El maestro queda asociado a 32–39 y el esclavo a 40–47.

Después de configurar ambos, `pic_reset` llama a `pic_disable`. `pic_enable` escribe las máscaras `0xFC` en el maestro y `0xFF` en el esclavo: un bit en uno enmascara esa IRQ. Así se habilitan IRQ0 y IRQ1, que tienen handlers implementados en esta etapa.

### 2. Inicialización desde el kernel

Después de cargar IDTR se ejecutan `call pic_reset` y `call pic_enable`. La CPU mantiene IF=0 hasta que la IDT y el PIC están listos. Más adelante `sti` permite atender las interrupciones externas enmascarables.

### 3. Handler del reloj, prólogo y epílogo

`_isr32` realiza estos pasos:

1. Guarda los ocho registros generales con `pushad`.
2. Limpia DF y alinea temporalmente la pila para llamar a C.
3. Llama a `pic_finish1`, que envía EOI al PIC maestro.
4. Recupera el marco de pila y llama a `next_clock`.
5. Restaura los registros con `popad` y retorna mediante `iret`.

Se conserva el orden del esqueleto, que indica enviar EOI antes de dibujar. EOI significa fin de servicio para el PIC; no habilita IF. La interrupt gate limpia IF al entrar, así que otras IRQ enmascarables no anidan durante el handler.

El prólogo guarda el estado del programa interrumpido y prepara las llamadas. El epílogo restaura ese estado. La CPU ya guardó EFLAGS, CS y EIP; si existe un cambio de privilegio, también guarda SS y ESP. `iret` restaura ese marco, incluidos los flags y el permiso de interrupciones. `ret` solo recuperaría la dirección de retorno de una llamada y dejaría el marco de interrupción mal interpretado.

La pila puede tener cualquier alineación al llegar una IRQ. Se guarda su posición en EBP, se alinea ESP a 16 bytes antes de llamar a C y luego se recupera su valor. El EBP original permanece protegido por `pushad`.

### 4. Handler del teclado

`_isr33` conserva los registros, limpia DF, prepara la pila y envía EOI al maestro. Después lee un byte del puerto `0x60`:

```asm
xor eax, eax
in al, 0x60
sub esp, 12
push eax
call process_scancode
mov esp, ebp
```

El argumento se pasa por pila según la convención de C de 32 bits. Los doce bytes de ajuste, junto con el argumento, mantienen la alineación requerida antes de `call`. Al terminar se restaura ESP, se ejecuta `popad` y se retorna con `iret`.

El byte leído es un scan code, no un carácter ASCII. La función provista convierte las pulsaciones a caracteres o acciones, y distingue códigos de liberación y teclas especiales. Por ejemplo, la tecla A genera `0x1E` al presionarla y `0x9E` al soltarla, con el juego de códigos usado por este entorno.

### 5. Handlers de las syscalls

Las rutinas temporales son:

```asm
_isr88:
    mov eax, 0x58
    iret

_isr98:
    mov eax, 0x62
    iret
```

Solo modifican EAX; no necesitan guardar otros registros porque no los usan. Un `pushad` seguido de `popad` sin ajustar el EAX guardado borraría el valor de retorno. No se envía EOI: estas llamadas son interrupciones de software y no provienen del PIC.

### 6. Habilitación y pruebas de software

El kernel ejecuta `sti` y luego:

```asm
xor eax, eax
int 88
syscall_88_lista:
int 98
syscall_98_lista:
nop
```

Las etiquetas permiten detenerse inmediatamente después de cada syscall e inspeccionar EAX. Las llamadas `int n` son explícitas y no dependen de IF; `sti` es necesario para las IRQ del reloj y del teclado.

El bucle final usa `hlt` y vuelve a esperar después de cada interrupción. De esta forma la CPU deja de ejecutar instrucciones mientras espera eventos, y el reloj y el teclado siguen siendo atendidos.

### 7. Por qué gira el reloj

El temporizador físico emulado genera IRQ0 periódicamente. Se reutiliza la configuración que deja el BIOS. El PIC la traduce al vector 32; la CPU consulta la IDT y ejecuta `_isr32`.

Cada llamada a `next_clock` incrementa `isrNumber` módulo cuatro y escribe uno de los caracteres `|`, `/`, `-`, `\` en fila 49, columna 79. El primer incremento pasa de cero a uno, por lo que empieza mostrando `/`. La sucesión de IRQ da la animación. Enviar EOI permite que el PIC entregue los siguientes ticks; `iret` devuelve el control al código interrumpido.

## Excepciones y diagnóstico

Las macros provistas `ISRNE` e `ISRE` normalizan el marco de excepciones: la primera agrega un código de error cero y la segunda usa el que ya puso la CPU. Luego se guardan registros generales, selectores y registros de control y se llama a `kernel_exception`.

El diagnóstico dibuja el nombre de la excepción y los registros; el handler queda en el ciclo fatal provisto. No se reanuda una instrucción que sigue fallando.

Debajo del comentario original para probar excepciones se dejó un ejemplo comentado de división por cero. Si se activa, genera #DE después de las syscalls y detiene el funcionamiento normal para mostrar el diagnóstico. Se deja comentado para poder usar teclado y reloj.

## Cómo compilar y verificar

Desde la raíz:

```sh
make -C src image
```

Para abrir QEMU y GDB, ejecutar `make gdb` desde `src/`. QEMU arranca pausado por `-S`; se debe ejecutar `continue` en GDB.

### Inspeccionar la IDT

```gdb
hbreak idt_cargada
continue
info idt
p idt[32]
p idt[33]
p idt[88]
p idt[98]
monitor info registers
```

`info idt` pertenece al script `orga2.py` que carga el Makefile. Si se inició GDB manualmente desde `src/`, ejecutar primero `source orga2.py`. El registro IDTR debe indicar la dirección de `idt` y límite `0x7FF`.

### Verificar las syscalls y el PIC

```gdb
delete breakpoints
hbreak syscall_88_lista
continue
p/x $eax
```

El valor debe ser `0x58`. Después:

```gdb
delete breakpoints
hbreak syscall_98_lista
continue
p/x $eax
monitor info pic
```

Se espera `0x62`, PIC maestro con `irq_base=20` y `imr=fc`, y esclavo con `irq_base=28` y `imr=ff`. Los valores del monitor están expresados en hexadecimal.

### Verificar reloj y teclado

```gdb
delete breakpoints
hbreak _isr32
continue
```

La ejecución se detiene al llegar una IRQ del reloj. Para probar el teclado, eliminar ese breakpoint, poner `hbreak process_scancode`, ejecutar `continue` y presionar una tecla en la ventana de QEMU. GDB mostrará el scan code recibido. Para observar la animación y escribir normalmente, eliminar los breakpoints y continuar.

En pruebas automáticas sin ventana, enviar `sendkey a` desde un monitor externo **mientras la VM está corriendo**; en este entorno la inyección con la máquina pausada no produjo la IRQ de teclado.

## Validación realizada

Se generó la imagen y se arrancó con QEMU. Las comprobaciones con GDB cubrieron:

- IDTR cargado con la base de `idt` y límite `0x7FF`.
- Direcciones, selector `0x08` y atributos `0x8E`/`0xEE` de las 25 entradas presentes.
- Limpieza de IF al entrar a una interrupt gate y restauración de EFLAGS mediante `iret`.
- Retorno de las syscalls con EAX=0x58 y EAX=0x62, preservando los demás registros y ESP.
- PIC remapeados y máscaras `0xFC`/`0xFF`.
- Seis IRQ0 reales consecutivas, actualización módulo cuatro del reloj y escritura en la celda VGA correcta.
- Conservación de los registros y flags del reloj, incluso con ESP desalineado y DF inicialmente activado.
- IRQ1 real con la pulsación y liberación de A, argumentos `0x1E` y `0x9E`, escritura de `a` y pila balanceada.
- Entrada a C desde el teclado con la alineación esperada y DF=0.
- Excepciones de CPU #DE y #GP provocadas solo en memoria del emulador: vector, código de error, EIP de la instrucción que falló y nombre en la pantalla de diagnóstico.

Las advertencias restantes de compilación corresponden al código provisto: comparación de signos en `sched.c` y ausencia de `.note.GNU-stack` en `isr.o`. No se ejecutaron tareas de ring 3; su cambio de contexto y pila corresponde a la parte 4.

## Referencias

- [Consigna original](../02_interrupciones.md) y estructuras, macros y rutinas auxiliares del repositorio.
- [Intel SDM, volumen 3A](https://cdrdv2-public.intel.com/874249/253668-090-sdm-vol-3a.pdf), capítulo de manejo de interrupciones y excepciones: IDT, puertas, privilegios y marcos de retorno.
- [Intel C600/X79 Datasheet](https://www.intel.com/content/dam/www/public/us/en/documents/datasheets/c600-series-chipset-datasheet.pdf), sección 5.9: PIC compatibles con 8259, palabras de inicialización y máscaras.
- [Monitor de QEMU](https://www.qemu.org/docs/master/system/monitor): inspección de dispositivos y comando `sendkey`.
