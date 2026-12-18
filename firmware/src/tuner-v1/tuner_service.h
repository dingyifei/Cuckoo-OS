#ifndef TIO_TUNER_SERVICE_H
#define TIO_TUNER_SERVICE_H
/* The tuner page in the menu (docs/tuner-design.md). One at a time, made when it opens and freed when it is gone and stock
 * has given the microphone back; nothing at start-up, nothing stored. UI thread only. app is the launcher's menu object. */
#include <stdbool.h>
bool tu_service_open(void *app);
bool tu_service_visible(void *app);
void tu_service_hidden(void *app);    /* the menu is hidden, or goes away for good */
void tu_service_wheel(void *app,int delta);
bool tu_service_event(void *event);   /* true: it was the page's key */
#endif
