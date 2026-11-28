; ** por compatibilidad se omiten tildes **
; ==============================================================================
; System Programming - ORGANIZACION DE COMPUTADOR II - FCEN
; ==============================================================================
;
; Definicion de rutinas de atencion de interrupciones

%include "print.mac"
%define CS_RING_0_SEL    (1 << 3)
%define DS_RING_3_SEL ((4 << 3) | 3)
%define SHARED_TICK_COUNT 0x1D000



%define CS_RING_3_SEL       ((2 << 3) | 3)
%define TASK_CODE_VIRTUAL   0x08000000
%define TASK_STACK_BASE     0x08003000
%define KERNEL_STACK_TOP    0x00025000


BITS 32

sched_task_offset:     dd 0xFFFFFFFF
sched_task_selector:   dw 0xFFFF

;; PIC
extern pic_finish1
extern process_scancode

;; Sched
extern sched_next_task
extern kernel_exception
extern page_fault_handler

;; Tasks
extern tasks_tick
extern tasks_screen_update
extern tasks_syscall_draw
extern tasks_input_process
extern tasks
extern current_task

;; Definición de MACROS
;; -------------------------------------------------------------------------- ;;

%macro ISRc 1
    push DWORD %1
    ; Stack State:
    ; [ INTERRUPT #] esp
    ; [ ERROR CODE ] esp + 0x04
    ; [ EIP        ] esp + 0x08
    ; [ CS         ] esp + 0x0c
    ; [ EFLAGS     ] esp + 0x10
    ; [ ESP        ] esp + 0x14 (if DPL(cs) == 3)
    ; [ SS         ] esp + 0x18 (if DPL(cs) == 3)

    ; GREGS
    pushad
    ; Check for privilege change before anything else.
    mov edx, [esp + (8*4 + 3*4)]

    ; SREGS
    xor eax, eax
    mov ax, ss
    push eax
    mov ax, gs
    push eax
    mov ax, fs
    push eax
    mov ax, es
    push eax
    mov ax, ds
    push eax
    mov ax, cs
    push eax

    ; CREGS
    mov eax, cr4
    push eax
    mov eax, cr3
    push eax
    mov eax, cr2
    push eax
    mov eax, cr0
    push eax

    cmp edx, CS_RING_0_SEL
    je .ring0_exception

    ; COMPLETAR (opcional) (Parte 4: Tareas):
    ;   Si caemos acá es porque una tarea causó una excepción
    ;   En lugar de frenar el sistema podríamos matar la tarea (o reiniciarla)
    ;   ¿Cómo harían eso?
    call kernel_exception
    add esp, 10*4
    popad

    xchg bx, bx
    jmp $


.ring0_exception:
    call kernel_exception
    add esp, 10*4
    popad

    xchg bx, bx
    jmp $

%endmacro

; ISR that pushes an exception code.
%macro ISRE 1
global _isr%1

_isr%1:
  ISRc %1
%endmacro

; ISR That doesn't push an exception code.
%macro ISRNE 1
global _isr%1

_isr%1:
  push DWORD 0x0
  ISRc %1
%endmacro

;; Rutina de atención de las EXCEPCIONES
;; -------------------------------------------------------------------------- ;;
ISRNE 0
ISRNE 1
ISRNE 2
ISRNE 3
ISRNE 4
ISRNE 5
ISRNE 6
ISRNE 7
ISRE 8
ISRNE 9
ISRE 10
ISRE 11
ISRE 12
ISRE 13
; El page fault tiene un handler propio para la pagina compartida a demanda.
ISRNE 15
ISRNE 16
ISRE 17
ISRNE 18
ISRNE 19
ISRNE 20

;; Rutina de atención de Page Fault ISRE 14 ; Descomentar esta rutina en la parte 3 (paginación)
;; -------------------------------------------------------------------------- ;;
global _isr14
_isr14:
    pushad
    test dword [esp + 32], 1 ; una violacion de permisos no se resuelve mapeando
    jnz .unhandled
    cld
    mov ebp, esp
    and esp, -16
    sub esp, 12
    mov eax, cr2
    push eax
    call page_fault_handler
    mov esp, ebp
    test eax, eax
    jz .unhandled
    popad
    add esp, 4 ; descartar error code
    iret
.unhandled:
    popad
    ISRc 14

;; Rutina de atención del RELOJ
;; -------------------------------------------------------------------------- ;;
global _isr32
; COMPLETAR (Parte 2: Interrupciones): La rutina se encuentra escrita parcialmente. Completar la rutina
_isr32:
    call save_current_task_context

    pushad
    cld
    mov ebp, esp
    and esp, -16
    ; 1. Le decimos al PIC que vamos a atender la interrupción
    ; COMPLETAR
    call pic_finish1

    ; 2. Imprimimos el reloj que gira en pantalla
    ; COMPLETAR
    call next_clock

    ; 3. Realizamos el cambio de tareas en caso de ser necesario
    ; COMPLETAR
    call sched_next_task
    .fin:
    ; 3. Actualizamos las estructuras compartidas ante el tick del reloj
    call tasks_tick
    ; 4. Actualizamos la "interfaz" del sistema en pantalla
   call tasks_screen_update
    mov esp, ebp
    popad
    jmp switch_to_usermode

;; Rutina de atención del TECLADO
;; -------------------------------------------------------------------------- ;;
global _isr33
; COMPLETAR: Implementar la rutina
_isr33:
    pushad
    ; 1. Le decimos al PIC que vamos a atender la interrupción
    cld
    mov ebp, esp
    and esp, -16
    call pic_finish1

    ; 2. Leemos la tecla desde el teclado y la procesamos con la funcion process_scancode (Durante Parte 2: Interrupciones) o tasks_input_process (Durante Parte 4: Tareas)
    xor eax, eax
    in al, 0x60
    sub esp, 12
    push eax                    ; Primer argumento de C (uint8_t scancode).
    call tasks_input_process
    mov esp, ebp                ; Descartar argumento y ajuste de alineacion.
    
    popad
    iret


;; Rutinas de atención de las SYSCALLS
;; -------------------------------------------------------------------------- ;;

global _isr88
; COMPLETAR: Implementar la rutina
; Para la seccion de interrupciones: que modifique el valor de eax por 0x58
; Para las secciones de paginación y tareas: que llame a la funcion task_syscall_draw
_isr88:
  pushad
  cld
  mov ebp, esp
  and esp, -16
  sub esp, 12
  push eax
  call tasks_syscall_draw
  mov esp, ebp
  popad
iret


; COMPLETAR: Implementar la rutina
; La rutina debe modificar el valor de eax por 0x62
global _isr98
_isr98:
  mov eax, 0x62
  
  iret




%define TASK_EAX      4
%define TASK_EBX      8
%define TASK_ECX     12
%define TASK_EDX     16
%define TASK_ESI     20
%define TASK_EDI     24
%define TASK_ESP     28
%define TASK_EBP     32
%define TASK_EIP     36
%define TASK_EFLAGS  40
%define TASK_CR3     44

global switch_to_usermode
switch_to_usermode:
  cli

  mov eax, [current_task]
  imul eax, 48                   ; sizeof(task_t)
  mov esi, tasks
  add esi, eax                   ; &tasks[current_task]

  mov eax, [esi + TASK_CR3]
  mov cr3, eax

    mov esp, KERNEL_STACK_TOP

    mov ax, DS_RING_3_SEL
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax

    ; Contexto para iret
    push dword DS_RING_3_SEL
    push dword [esi + TASK_ESP]
    push dword [esi + TASK_EFLAGS]
    push dword CS_RING_3_SEL
    push dword [esi + TASK_EIP]

    ; Restaurar registros desde la estructura
    mov eax, [esi + TASK_EAX]
    mov ebx, [esi + TASK_EBX]
    mov ecx, [esi + TASK_ECX]
    mov edx, [esi + TASK_EDX]
    mov edi, [esi + TASK_EDI]
    mov ebp, [esi + TASK_EBP]

    ; Último: dejamos de necesitar el puntero
    mov esi, [esi + TASK_ESI]

iret

global save_current_task_context
save_current_task_context:
  pushad
  mov eax, [current_task] ; Leer el índice
  imul eax, 48            ; sizeof(task_t): 12 campos de 4 bytes
  mov esi, tasks
  add esi, eax            ; esi = &tasks[current_task]

 ; Registros originales guardados por pushad
    mov eax, [esp + 28]
    mov [esi + TASK_EAX], eax

    mov eax, [esp + 16]
    mov [esi + TASK_EBX], eax

    mov eax, [esp + 24]
    mov [esi + TASK_ECX], eax

    mov eax, [esp + 20]
    mov [esi + TASK_EDX], eax

    mov eax, [esp + 4]
    mov [esi + TASK_ESI], eax

    mov eax, [esp]
    mov [esi + TASK_EDI], eax

    mov eax, [esp + 8]
    mov [esi + TASK_EBP], eax

    ; Contexto de usuario apilado por la CPU
    mov eax, [esp + 36]
    mov [esi + TASK_EIP], eax

    mov eax, [esp + 44]
    mov [esi + TASK_EFLAGS], eax

    mov eax, [esp + 48]
    mov [esi + TASK_ESP], eax

    mov eax, cr3
    mov [esi + TASK_CR3], eax


  popad
ret


; PushAD Order
%define offset_EAX 28
%define offset_ECX 24
%define offset_EDX 20
%define offset_EBX 16
%define offset_ESP 12
%define offset_EBP 8
%define offset_ESI 4
%define offset_EDI 0


;; Funciones Auxiliares
;; -------------------------------------------------------------------------- ;;
isrNumber:           dd 0x00000000
isrClock:            db '|/-\'
next_clock:
        pushad
        inc DWORD [isrNumber]
        mov ebx, [isrNumber]
        cmp ebx, 0x4
        jl .ok
                mov DWORD [isrNumber], 0x0
                mov ebx, 0
        .ok:
                add ebx, isrClock
                print_text_pm ebx, 1, 0x0f, 49, 79
                popad
        ret
