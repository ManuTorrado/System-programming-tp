/* ** por compatibilidad se omiten tildes **
================================================================================
 TALLER System Programming - ORGANIZACION DE COMPUTADOR II - FCEN
================================================================================

  Rutinas del controlador de interrupciones.
*/
#include "pic.h"

#define PIC1_PORT 0x20
#define PIC2_PORT 0xA0

static __inline __attribute__((always_inline)) void outb(uint32_t port,
                                                         uint8_t data) {
  __asm __volatile("outb %0,%w1" : : "a"(data), "d"(port));
}
void pic_finish1(void) { outb(PIC1_PORT, 0x20); }
void pic_finish2(void) {
  outb(PIC1_PORT, 0x20);
  outb(PIC2_PORT, 0x20);
}

// COMPLETAR: implementar pic_reset()
void pic_reset() {
  // ICW1: inicializacion en cascada, por flanco y con ICW4.
  outb(PIC1_PORT, 0x11);
  outb(PIC2_PORT, 0x11);
  // ICW2: vectores base, sin solaparlos con las excepciones de la CPU.
  outb(PIC1_PORT + 1, 0x20);
  outb(PIC2_PORT + 1, 0x28);
  // ICW3: el esclavo esta conectado a IRQ2 del maestro.
  outb(PIC1_PORT + 1, 0x04);
  outb(PIC2_PORT + 1, 0x02);
  // ICW4: modo 8086, EOI explicito.
  outb(PIC1_PORT + 1, 0x01);
  outb(PIC2_PORT + 1, 0x01);
  pic_disable();
}

void pic_enable() {
  // Solo IRQ0 (reloj) e IRQ1 (teclado) tienen handlers en esta etapa.
  outb(PIC1_PORT + 1, 0xFC);
  outb(PIC2_PORT + 1, 0xFF);
}

void pic_disable() {
  outb(PIC1_PORT + 1, 0xFF);
  outb(PIC2_PORT + 1, 0xFF);
}
