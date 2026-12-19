#include <postgresql/libpq-fe.h>
#include <stdint.h>
typedef struct SLPage SLPage;
SLPage *sl_pack(const PGresult *, size_t, size_t, size_t *, size_t *);
const uint8_t *sl_cell(const SLPage *, size_t, size_t *);
void sl_free(SLPage *);
void sl_search(const SLPage *, size_t, const uint8_t *, size_t, uint8_t *, size_t);
