; ** por compatibilidad se omiten tildes **
; ==============================================================================
; TALLER System Programming - Arquitectura y Organizacion de Computadoras - FCEN
; ==============================================================================

%include "print.mac"

global start


; COMPLETAR - Agreguen declaraciones extern según vayan necesitando
extern GDT_DESC
extern screen_draw_layout
extern idt_init, IDT_DESC
extern pic_reset, pic_enable

extern switch_to_usermode
extern idle

extern mmu_init_kernel_dir

global gdt_cargada, modo_protegido, bienvenida_pm_lista, pantalla_lista
global idt_cargada, syscall_88_lista, syscall_98_lista, kernel_listo

; COMPLETAR - Definan correctamente estas constantes cuando las necesiten
;%define CS_RING_0_SEL ??   
;%define DS_RING_0_SEL ??   
; Mismos indices que en defines.h (NASM no incluye headers de C).


%define GDT_IDX_CODE_0 1
%define GDT_IDX_DATA_0 3
%define CS_RING_0_SEL (GDT_IDX_CODE_0 << 3) 
%define DS_RING_0_SEL (GDT_IDX_DATA_0 << 3) 
%define KERNEL_STACK_TOP 0x25000
%define TEXT_WHITE_ON_BLACK 0x0F


%define TASK_IDLE_CODE_START  (0x0001C000)

%define GDT_IDX_TASK_INITIAL 11    
%define GDT_IDX_TASK_IDLE    12  
%define GDT_TSS_START 13

; --- constantes de tareas
%define TASK_IDLE_PHY 0x0001C000
%define TSS_INITIAL_SEL (GDT_IDX_TASK_INITIAL << 3)  ; TI=0, RPL=0
%define TSS_IDLE_SEL    (GDT_IDX_TASK_IDLE    << 3)

extern tss_init
extern tasks_screen_draw

extern tasks_init


extern mmu_init_task_dir

BITS 16
;; Saltear seccion de datos
jmp start

;;
;; Seccion de datos.
;; -------------------------------------------------------------------------- ;;
start_rm_msg db     'Iniciando kernel en Modo Real'
start_rm_len equ    $ - start_rm_msg

start_pm_msg db     'Iniciando kernel en Modo Protegido'
start_pm_len equ    $ - start_pm_msg

;;
;; Seccion de código.
;; -------------------------------------------------------------------------- ;;

;; Punto de entrada del kernel.
BITS 16
start:
    ; ==============================
    ; ||  Salto a modo protegido  ||
    ; ==============================

    ; COMPLETAR - Deshabilitar interrupciones (Parte 1: Pasake a modo protegido)
    cli

    ; Cambiar modo de video a 80 X 50
    mov ax, 0003h
    int 10h ; set mode 03h
    xor bx, bx
    mov ax, 1112h
    int 10h ; load 8x8 font
    print_text_rm start_rm_msg, start_rm_len, 0x5, 0, 0  ; COMPLETAR - Imprimir mensaje de bienvenida - MODO REAL (Parte 1: Pasake a modo protegido)
    ; (revisar las funciones definidas en print.mac y los mensajes se encuentran en la
    ; sección de datos)
    call A20_enable; COMPLETAR - Habilitar A20 (Parte 1: Pasake a modo protegido)
    ; (revisar las funciones definidas en a20.asm)
    ; COMPLETAR - los defines para la GDT en defines.h y las entradas de la GDT en gdt.c
    lgdt [GDT_DESC] ; COMPLETAR - Cargar la GDT (Parte 1: Pasake a modo protegido)
    mov eax, cr0; COMPLETAR - Setear el bit PE del registro CR0 (Parte 1: Pasake a modo protegido)
    or eax, 1 
    mov cr0, eax
    ; COMPLETAR - Saltar a modo protegido (far jump) (Parte 1: Pasake a modo protegido)
    jmp CS_RING_0_SEL:modo_protegido  ; (recuerden que un far jmp se especifica como jmp CS_selector:address)
    ; Pueden usar la constante CS_RING_0_SEL definida en este archivo
 
BITS 32
modo_protegido:
    ; COMPLETAR (Parte 1: Pasake a modo protegido) - A partir de aca, todo el codigo se va a ejectutar en modo protegido
 
    ; Establecer selectores de segmentos DS, ES, GS, FS y SS en el segmento de datos de nivel 0
    ; Pueden usar la constante DS_RING_0_SEL definida en este archivo
    mov ax, DS_RING_0_SEL
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax

    ; COMPLETAR - Establecer el tope y la base de la pila (Parte 1: Pasake a modo protegido)
    mov esp, 0x25000
    mov ebp, 0x25000

    ;xor ebp, ebp ;limpiamos la base
    ; COMPLETAR - Imprimir mensaje de bienvenida - MODO PROTEGIDO (Parte 1: Pasake a modo protegido)
    print_text_pm start_rm_msg, start_rm_len, 0x5, 0, 0  
    ; COMPLETAR - Inicializar pantalla (Parte 1: Pasake a modo protegido)
paginacion:
    ; ===================================
    ; ||     (Parte 3: Paginación)     ||
    ; ===================================

    ; COMPLETAR - los defines para la MMU en defines.h
    ; COMPLETAR - las funciones en mmu.c
    ; COMPLETAR - reemplazar la implementacion de la interrupcion 88 (ver comentarios en isr.asm)
    ; COMPLETAR - La rutina de atención del page fault en isr.asm
    ; COMPLETAR - Inicializar el directorio de paginas

    ; COMPLETAR - Cargar directorio de paginas 

    ; COMPLETAR - Habilitar paginacion 

    ; Llamar a mmu_init_kernel_dir para crear el directorio del kernel + identity map
    call mmu_init_kernel_dir

    ; El valor devuelto en EAX es la direccion física del Page Directory
    mov cr3, eax        ; Cargar Page Directory en CR3

    ; Habilitar paginacion -> setear bit PG del CR0 (bit 31)
    mov eax, cr0
    or eax, 0x80000000  ; Set PG = 1
    mov cr0, eax

 


    ; ========================
    ; ||  (Parte 4: Tareas) ||
    ; ========================

    ; COMPLETAR - reemplazar la implementacion de la interrupcion 88 (ver comentarios en isr.asm)
    ; COMPLETAR - las funciones en tss.c
    ; COMPLETAR - Inicializar tss

    ; COMPLETAR - Inicializar el scheduler

    ; COMPLETAR - Inicializar las tareas

iniciar_tareas:
call tss_init

   mov ax, TSS_INITIAL_SEL
   ltr ax ; cargamos el valor de tr en ax

    ; ===================================
    ; ||   (Parte 2: Interrupciones)   ||
    ; ===================================

    ; COMPLETAR - las funciones en idt.c

    ; COMPLETAR - Inicializar y cargar la IDT
   lidt [IDT_DESC]
   call idt_init
    ; COMPLETAR - Reiniciar y habilitar el controlador de interrupciones (ver pic.c)

   call pic_reset
   call pic_enable

    ; COMPLETAR - Rutinas de atención de reloj, teclado, e interrupciones 88 y 89 (en isr.asm)


   ; COMPLETAR (Parte 4: Tareas)- Cargar tarea inicial

    ; COMPLETAR - Habilitar interrupciones (!! en etapas posteriores, evaluar si se debe comentar este código !!)
    ; IF se habilita al restaurar los EFLAGS de Idle con iret.
    ; NOTA: Pueden chequear que las interrupciones funcionen forzando a que se
    ;       dispare alguna excepción (lo más sencillo es usar la instrucción
    ;       `int3`)
    ;int3

    ; COMPLETAR - Probar Sys_call (para etapas posteriores, comentar este código)

    ; COMPLETAR - Probar generar una excepción (para etapas posteriores, comentar este código)
    
    ; ========================
    ; ||  (Parte 4: Tareas)  ||
    ; ========================
    
    ; COMPLETAR - Inicializar el directorio de paginas de la tarea de prueba

; 1. Inicializar el directorio de páginas de la tarea

    ; COMPLETAR - Cargar directorio de paginas de la tarea

call tasks_init
call switch_to_usermode

    ; COMPLETAR - Restaurar directorio de paginas del kernel


    ; COMPLETAR - Saltar a la primera tarea: Idle
; 

;call switch_to_usermode


    ; Ciclar infinitamente 
    mov eax, 0xFFFF
    mov ebx, 0xFFFF
    mov ecx, 0xFFFF
    mov edx, 0xFFFF
    jmp $


%include "a20.asm"
