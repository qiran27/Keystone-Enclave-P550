#include <sbi/sbi_ipi.h>
#include <sbi/sbi_scratch.h>
#include <sbi/sbi_error.h>
#include <sbi/sbi_fifo.h>
#include <sbi/sbi_heap.h>
#include <sbi/sbi_platform.h>
#include <sbi/sbi_console.h>
#include <sbi/riscv_atomic.h>
#include <sbi/riscv_barrier.h>
#include <sbi/sbi_timer.h>
#include "ipi.h"
#include "pmp.h"

/*
 * OpenSBI 1.6 no longer embeds arbitrary callbacks in sbi_tlb_info.  PMP
 * updates therefore use a dedicated IPI event.  Keep a FIFO on every HART,
 * like OpenSBI's TLB IPI implementation, so two HARTs can issue PMP updates
 * concurrently without waiting for each other while holding a global lock.
 */
#define PMP_IPI_FIFO_ENTRIES 8

static unsigned long pmp_ipi_sync_off;
static unsigned long pmp_ipi_fifo_off;
static unsigned long pmp_ipi_fifo_mem_off;
static u32 pmp_ipi_event = SBI_IPI_EVENT_MAX;

static void sbi_pmp_ipi_local_update(const struct sbi_pmp_ipi_info *info)
{
  if (info->type == SBI_PMP_IPI_TYPE_SET) {
    pmp_set_keystone(info->rid, info->perm);
  } else {
    pmp_unset(info->rid);
  }
}

static bool pmp_ipi_process_once(struct sbi_scratch *scratch)
{
  struct sbi_pmp_ipi_info info;
  struct sbi_scratch *source_scratch;
  struct sbi_fifo *fifo =
      sbi_scratch_offset_ptr(scratch, pmp_ipi_fifo_off);
  atomic_t *source_sync;

  if (sbi_fifo_dequeue(fifo, &info))
    return false;

  sbi_pmp_ipi_local_update(&info);
  source_scratch = sbi_hartindex_to_scratch(info.source_hartindex);
  if (source_scratch) {
    source_sync = sbi_scratch_offset_ptr(source_scratch, pmp_ipi_sync_off);
    atomic_sub_return(source_sync, 1);
  }

  return true;
}

static void pmp_ipi_process(struct sbi_scratch *scratch)
{
  while (pmp_ipi_process_once(scratch))
    ;
}

static void pmp_ipi_sync(struct sbi_scratch *scratch)
{
  atomic_t *sync = sbi_scratch_offset_ptr(scratch, pmp_ipi_sync_off);
  const struct sbi_timer_device *timer = sbi_timer_get_device();
  const struct sbi_platform *platform = sbi_platform_ptr(scratch);
  u64 retry_ticks = timer && timer->timer_freq ? timer->timer_freq / 100 : 0;
  u64 last_retry = sbi_timer_value();
  unsigned long retries = 0;

  while (atomic_read(sync) > 0) {
    /* Service an inbound PMP request while waiting to avoid AB/BA deadlock. */
    if (!pmp_ipi_process_once(scratch))
      cpu_relax();

    if (retry_ticks && sbi_timer_value() - last_retry >= retry_ticks) {
      struct sbi_scratch *remote_scratch;
      struct sbi_fifo *remote_fifo;
      u32 remote_hartindex;
      u16 queued;

      last_retry = sbi_timer_value();
      retries++;
      for (remote_hartindex = 0;
           remote_hartindex < sbi_platform_hart_count(platform);
           remote_hartindex++) {
        remote_scratch = sbi_hartindex_to_scratch(remote_hartindex);
        if (!remote_scratch || remote_scratch == scratch)
          continue;

        remote_fifo = sbi_scratch_offset_ptr(remote_scratch,
                                             pmp_ipi_fifo_off);
        queued = sbi_fifo_avail(remote_fifo);
        if (!queued)
          continue;

        /*
         * sbi_ipi_send() already published the event bit.  Reassert only
         * the raw interrupt so the normal OpenSBI handler drains the FIFO.
         */
        sbi_ipi_raw_send(remote_hartindex);
        if (retries == 1 || !(retries % 100))
          sbi_printf("[KS-P550-PMP-IPI-RETRY] source=%lu target=%u queued=%u pending=%ld retries=%lu\n",
                     current_hartindex(), remote_hartindex,
                     (unsigned int)queued,
                     atomic_read(sync), retries);
      }
    }
  }
}

static int pmp_ipi_update(struct sbi_scratch *scratch,
                          struct sbi_scratch *remote_scratch,
                          u32 remote_hartindex, void *data)
{
  struct sbi_pmp_ipi_info *info = data;
  struct sbi_fifo *remote_fifo;
  atomic_t *sync;

  (void) remote_hartindex;
  if (scratch == remote_scratch) {
    sbi_pmp_ipi_local_update(info);
    return SBI_IPI_UPDATE_BREAK;
  }

  remote_fifo = sbi_scratch_offset_ptr(remote_scratch, pmp_ipi_fifo_off);
  /* Publish the outstanding count before a remote drain can acknowledge. */
  sync = sbi_scratch_offset_ptr(scratch, pmp_ipi_sync_off);
  atomic_add_return(sync, 1);
  if (sbi_fifo_enqueue(remote_fifo, info, false) < 0) {
    atomic_sub_return(sync, 1);
    pmp_ipi_process_once(scratch);
    return SBI_IPI_UPDATE_RETRY;
  }

  return SBI_IPI_UPDATE_SUCCESS;
}

static const struct sbi_ipi_event_ops pmp_ipi_ops = {
  .name = "IPI_KEYSTONE_PMP",
  .update = pmp_ipi_update,
  .sync = pmp_ipi_sync,
  .process = pmp_ipi_process,
};

int sbi_pmp_ipi_init(bool cold_boot)
{
  int event;
  void *fifo_mem;
  atomic_t *sync;
  struct sbi_fifo *fifo;
  struct sbi_scratch *scratch = sbi_scratch_thishart_ptr();

  if (cold_boot) {
    pmp_ipi_sync_off = sbi_scratch_alloc_offset(sizeof(*sync));
    if (!pmp_ipi_sync_off)
      return SBI_ENOMEM;

    pmp_ipi_fifo_off = sbi_scratch_alloc_offset(sizeof(*fifo));
    if (!pmp_ipi_fifo_off)
      return SBI_ENOMEM;

    pmp_ipi_fifo_mem_off = sbi_scratch_alloc_offset(sizeof(fifo_mem));
    if (!pmp_ipi_fifo_mem_off)
      return SBI_ENOMEM;

    event = sbi_ipi_event_create(&pmp_ipi_ops);
    if (event < 0)
      return event;
    pmp_ipi_event = event;
  } else if (!pmp_ipi_sync_off || !pmp_ipi_fifo_off ||
             !pmp_ipi_fifo_mem_off ||
             pmp_ipi_event == SBI_IPI_EVENT_MAX) {
    return SBI_ENODEV;
  }

  sync = sbi_scratch_offset_ptr(scratch, pmp_ipi_sync_off);
  fifo = sbi_scratch_offset_ptr(scratch, pmp_ipi_fifo_off);
  fifo_mem = sbi_scratch_read_type(scratch, void *, pmp_ipi_fifo_mem_off);
  if (!fifo_mem) {
    fifo_mem = sbi_malloc(PMP_IPI_FIFO_ENTRIES * SBI_PMP_IPI_INFO_SIZE);
    if (!fifo_mem)
      return SBI_ENOMEM;
    sbi_scratch_write_type(scratch, void *, pmp_ipi_fifo_mem_off, fifo_mem);
  }

  ATOMIC_INIT(sync, 0);
  sbi_fifo_init(fifo, fifo_mem, PMP_IPI_FIFO_ENTRIES,
                SBI_PMP_IPI_INFO_SIZE);
  return 0;
}

int send_and_sync_pmp_ipi(int region_idx, int type, uint8_t perm)
{
  int rc;
  struct sbi_pmp_ipi_info info;

  if (pmp_ipi_event == SBI_IPI_EVENT_MAX)
    return SBI_ENODEV;

  info.type = type;
  info.rid = region_idx;
  info.perm = perm;
  info.source_hartindex = current_hartindex();

  /* hbase == -1 selects all interruptible HARTs in the current domain. */
  rc = sbi_ipi_send_many(0, -1UL, pmp_ipi_event, &info);

  return rc;
}

