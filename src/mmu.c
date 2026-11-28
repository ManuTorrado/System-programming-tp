/* ** por compatibilidad se omiten tildes **
================================================================================
 TRABAJO PRACTICO 3 - System Programming - ORGANIZACION DE COMPUTADOR II - FCEN
================================================================================

  Definicion de funciones del manejador de memoria
*/

#include "mmu.h"
#include "i386.h"

#include "kassert.h"

static pd_entry_t *kpd = (pd_entry_t *)KERNEL_PAGE_DIR;
static pt_entry_t *kpt = (pt_entry_t *)KERNEL_PAGE_TABLE_0;

static const uint32_t identity_mapping_end = 0x003FFFFF;
static const uint32_t user_memory_pool_end = 0x02FFFFFF;

static paddr_t next_free_kernel_page = 0x100000;
static paddr_t next_free_user_page = 0x400000;

/**
 * kmemset asigna el valor c a un rango de memoria interpretado
 * como un rango de bytes de largo n que comienza en s
 * @param s es el puntero al comienzo del rango de memoria
 * @param c es el valor a asignar en cada byte de s[0..n-1]
 * @param n es el tamaño en bytes a asignar
 * @return devuelve el puntero al rango modificado (alias de s)
 */
static inline void *kmemset(void *s, int c, size_t n)
{
  uint8_t *dst = (uint8_t *)s;
  for (size_t i = 0; i < n; i++)
  {
    dst[i] = c;
  }
  return dst;
}

/**
 * zero_page limpia el contenido de una página que comienza en addr
 * @param addr es la dirección del comienzo de la página a limpiar
 */
static inline void zero_page(vaddr_t addr)
{
  kmemset((void *)addr, 0x00, PAGE_SIZE);
}

void mmu_init(void) {}

/**
 * mmu_next_free_kernel_page devuelve la dirección física de la próxima página de kernel disponible.
 * Las páginas se obtienen en forma incremental, siendo la primera: next_free_kernel_page
 * @return devuelve la dirección de memoria de comienzo de la próxima página libre de kernel
 */
paddr_t mmu_next_free_kernel_page(void)
{
  next_free_kernel_page += PAGE_SIZE;

  return MMU_ENTRY_PADDR(next_free_kernel_page);
}
/**
 * mmu_next_free_user_page devuelve la dirección de la próxima página de usuarix disponible
 * @return devuelve la dirección de memoria de comienzo de la próxima página libre de usuarix
 */
paddr_t mmu_next_free_user_page(void)
{
  next_free_user_page += PAGE_SIZE;
  return MMU_ENTRY_PADDR(next_free_user_page);
}
/**
 * mmu_init_kernel_dir inicializa las estructuras de paginación vinculadas al kernel y
 * realiza el identity mapping
 * @return devuelve la dirección de memoria de la página donde se encuentra el directorio
 * de páginas usado por el kernel
 */
paddr_t mmu_init_kernel_dir(void)
{
  // Limpiar PD y PT
  zero_page((paddr_t)kpd);
  zero_page((paddr_t)kpt);
  zero_page(SHARED);
  // Esta inicializacion se ejecuta antes de habilitar paginacion.
  zero_page(ON_DEMAND_MEM_START_PHYSICAL);

  // Identity map primeros 4MB
  for (uint32_t i = 0; i < 1024; i++)
  {

    // physical address = indice * size
    paddr_t phys = i * PAGE_SIZE;

    kpt[i].attrs = MMU_P | MMU_W; // flags (present + writables)
    kpt[i].page = phys >> 12;     // page frame number
  }

  // PDE[0] -> apunta a kpt
  kpd[0].attrs = MMU_P | MMU_W; // flags (present + writable)
  kpd[0].pt = ((paddr_t)kpt) >> 12;

  return (paddr_t)kpd; // physical address of PD
}
/**
 * mmu_map_page agrega las entradas necesarias a las estructuras de paginación de modo de que
 * la dirección virtual virt se traduzca en la dirección física phy con los atributos definidos en attrs
 * @param cr3 el contenido que se ha de cargar en un registro CR3 al realizar la traducción
 * @param virt la dirección virtual que se ha de traducir en phy
 * @param phy la dirección física que debe ser accedida (dirección de destino)
 * @param attrs los atributos a asignar en la entrada de la tabla de páginas
 */
void mmu_map_page(uint32_t cr3, vaddr_t virt, paddr_t phy, uint32_t attrs)
{

  pd_entry_t *pd = (pd_entry_t *)CR3_TO_PAGE_DIR(cr3); // Base de la tabla apuntada por CR3

  uint32_t pd_i = VIRT_PAGE_DIR(virt);   // page directory index
  uint32_t pt_i = VIRT_PAGE_TABLE(virt); // page table index

  // si no hay page table, la creo y la limpio
  if (!(pd[pd_i].attrs & MMU_P))
  {
    paddr_t new_pt = mmu_next_free_kernel_page();

    zero_page(new_pt); // limpio la pagina

    pd[pd_i].pt = new_pt >> 12;
    pd[pd_i].attrs = attrs | MMU_P; // prender bit Present
  }
  // La PDE debe permitir los accesos de todas sus PTEs. Cada PTE conserva
  // sus propios permisos (por ejemplo, codigo de solo lectura y pila writable).
  pd[pd_i].attrs |= attrs | MMU_P;

  // Desde aca las estructuras existen con bit present

  // Obtener puntero a la tabla
  paddr_t pt_phys = (paddr_t)pd[pd_i].pt << 12;
  pt_entry_t *pt = (pt_entry_t *)pt_phys; // identity mapping (kernel = phys)

  // Cargar la entrada en la tabla
  pt[pt_i].page = phy >> 12;      // frame phys de la pagina
  pt[pt_i].attrs = attrs | MMU_P; // flags + Present
}

/**
 * mmu_unmap_page elimina la entrada vinculada a la dirección virt en la tabla de páginas correspondiente
 * @param virt la dirección virtual que se ha de desvincular
 * @return la dirección física de la página desvinculada
 */
paddr_t mmu_unmap_page(uint32_t cr3, vaddr_t virt)
{
  uint32_t pd_i = VIRT_PAGE_DIR(virt);
  uint32_t pt_i = VIRT_PAGE_TABLE(virt);

  pd_entry_t *pd = (pd_entry_t *)CR3_TO_PAGE_DIR(cr3);

  // Bit present disabled -> nada que hacer
  if (!(pd[pd_i].attrs & MMU_P))
  {
    return 0;
  }

  // Obtener la page table a partir del frame
  paddr_t pt_phys = (paddr_t)pd[pd_i].pt << 12;
  pt_entry_t *pt = (pt_entry_t *)pt_phys;

  // Si la PTE no esta presente, tampoco hay pagina
  if (!(pt[pt_i].attrs & MMU_P))
  {
    return 0;
  }

  // Guardar el frame fisico de la pagina a desvincular
  paddr_t phy = (paddr_t)pt[pt_i].page << 12;

  // Limpiar la entrada de la tabla
  pt[pt_i].attrs = 0;
  pt[pt_i].page = 0;

  tlbflush();

  return phy;
}

#define DST_VIRT_PAGE 0xA00000
#define SRC_VIRT_PAGE 0xB00000

/**
 * copy_page copia el contenido de la página física localizada en la dirección src_addr a la página física ubicada en dst_addr
 * @param dst_addr la dirección a cuya página queremos copiar el contenido
 * @param src_addr la dirección de la página cuyo contenido queremos copiar
 *
 * Esta función mapea ambas páginas a las direcciones SRC_VIRT_PAGE y DST_VIRT_PAGE, respectivamente, realiza
 * la copia y luego desmapea las páginas. Usar la función rcr3 definida en i386.h para obtener el cr3 actual
 */
void copy_page(paddr_t dst_addr, paddr_t src_addr)
{
  uint32_t cr3 = rcr3(); // obtenemos cr3

  // hacemos los mappings
  mmu_map_page(cr3, SRC_VIRT_PAGE, src_addr, MMU_W);

  mmu_map_page(cr3, DST_VIRT_PAGE, dst_addr, MMU_W);

  // ya mapeadas, las puedo direccionar
  vaddr_t *src = (vaddr_t *)SRC_VIRT_PAGE;
  vaddr_t *dst = (vaddr_t *)DST_VIRT_PAGE;

  // copiamos memoria
  for (size_t i = 0; i < PAGE_SIZE; i++)
  {
    dst[i] = src[i];
  }
  // no uso mas las paginas, las desmapeo
  mmu_unmap_page(cr3, SRC_VIRT_PAGE);
  mmu_unmap_page(cr3, DST_VIRT_PAGE);
}

/**
 * mmu_init_task_dir inicializa las estructuras de paginación vinculadas a una tarea cuyo código se encuentra en la dirección phy_start
 * @pararm phy_start es la dirección donde comienzan las dos páginas de código de la tarea asociada a esta llamada
 * @return el contenido que se ha de cargar en un registro CR3 para la tarea asociada a esta llamada
 */
paddr_t mmu_init_task_dir(paddr_t phy_start)
{
  // Crear un nuevo directorio de paginas para la tarea
  paddr_t task_pd_phys = mmu_next_free_kernel_page();
  zero_page(task_pd_phys);

  pd_entry_t *task_pd = (pd_entry_t *)task_pd_phys;

  //
  task_pd[0] = kpd[0]; //  identity mapping
  // mapear las 2 paginas de codigo a partir de 0x08000000, solo lectura
  vaddr_t code_virt = 0x08000000;
  paddr_t code_phys = phy_start;
  uint32_t code_attrs = MMU_U;

  // mmm, checkear
  mmu_map_page(task_pd_phys, code_virt, code_phys, code_attrs);
  mmu_map_page(task_pd_phys, code_virt + PAGE_SIZE, code_phys + PAGE_SIZE, code_attrs);

  // Reservar una pagina para el stack desde el area de usuario
  paddr_t stack_phys = mmu_next_free_user_page();
  vaddr_t stack_virt = TASK_STACK_BASE - PAGE_SIZE;
  uint32_t stack_attrs = MMU_U | MMU_W; // lectura-escritura

  mmu_map_page(task_pd_phys, stack_virt, stack_phys, stack_attrs);

  // Mapear la psgina de memoria compartida despues del stack
  vaddr_t shared_virt = TASK_SHARED_PAGE;
  paddr_t shared_phys = SHARED;
  uint32_t shared_attrs = MMU_U; // el kernel actualiza el entorno; usuario lo lee

  mmu_map_page(task_pd_phys, shared_virt, shared_phys, shared_attrs);

  // Devolver la direccion fisica del nuevo directorio (esto va al CR3 de la tarea)
  return task_pd_phys;
}

// COMPLETAR: devuelve true si se atendió el page fault y puede continuar la ejecución
// y false si no se pudo atender
bool page_fault_handler(vaddr_t virt)
{
  if (virt < ON_DEMAND_MEM_START_VIRTUAL ||
      virt > ON_DEMAND_MEM_END_VIRTUAL) {
    return false;
  }
  mmu_map_page(rcr3(), ON_DEMAND_MEM_START_VIRTUAL,
               ON_DEMAND_MEM_START_PHYSICAL, MMU_U | MMU_W);
  tlbflush();
  return true;
}
