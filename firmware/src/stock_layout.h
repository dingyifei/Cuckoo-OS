#ifndef TIO_STOCK_LAYOUT_H
#define TIO_STOCK_LAYOUT_H
/* Stock object layout on the tree's one stock base. Every value has two witnesses (a derived value: one, plus its
 * parts) in tests/stock_layout_witnesses.json, checked by tests/stock_layout_test.py against the stock AP.
 * Stock addresses are not here: link.ld, build-inputs.json edits and the active rebase table hold them.
 * Module-owned models (tile ids, wire formats, the module tail) are not here either. */
#if !defined(TD_STOCK_10412) || !defined(TD_STOCK_1055) || !defined(TD_STOCK_10512) || !defined(TD_STOCK_10611)
#error stock_layout.h: every TD_STOCK_* base define must be set (build.py stock_defines; host tests: tests/host_layout.py)
#endif
#if TD_STOCK_10412 + TD_STOCK_1055 + TD_STOCK_10512 + TD_STOCK_10611 != 1
#error stock_layout.h: exactly one TD_STOCK_* base define must be 1
#endif
#if !TD_STOCK_10611
#error stock_layout.h: no proven layout for this stock base (proven: 1.0.6.11; released 1.0.5.x trees rebuild from their fw/tmgN tags)
#endif

/* Stock carousel menu object: allocated by the module, built by the stock constructor. */
/* Menu object: size of the stock object; the module tail follows it. */
#define TIO_STOCK_MENU_BYTES 0x10cu
/* Menu object: the root LVGL object, parent of the dots container. */
#define TIO_STOCK_MENU_ROOT 0x4u
/* Menu object: the lottie animation object. */
#define TIO_STOCK_MENU_LOTTIE 0x8u
/* Menu object: first of the per-tile row pointers. */
#define TIO_STOCK_MENU_ROWS 0xcu
/* Menu object: number of stock tiles (rows, labels and dots). */
#define TIO_STOCK_MENU_TILES 8u
/* Menu object: the dots container. */
#define TIO_STOCK_MENU_DOTS_PARENT 0x6cu
/* Menu object: first of the per-tile dot pointers. */
#define TIO_STOCK_MENU_DOTS 0x70u
/* Menu object: the selected tile index. */
#define TIO_STOCK_MENU_SELECTED 0x98u
/* Menu object: the tile index the label shows. */
#define TIO_STOCK_MENU_LABEL_INDEX 0x9cu
/* Menu object: the current animation frame. */
#define TIO_STOCK_MENU_FRAME 0xa0u
/* Menu object: the byte that says the wheel listener is registered. */
#define TIO_STOCK_MENU_ACTIVE 0xa4u
/* Menu object: the embedded carousel motion state. */
#define TIO_STOCK_MENU_MOTION 0xb0u
/* Carousel motion state: the item count. */
#define TIO_STOCK_MOTION_COUNT 0x0u
/* Carousel motion state: the rounded scroll position (a float). */
#define TIO_STOCK_MOTION_POSITION 0x10u
/* Menu object: the scroll position the slide renderer draws (derived from its two parts). */
#define TIO_MENU_SCROLL_POSITION_OFFSET (TIO_STOCK_MENU_MOTION+TIO_STOCK_MOTION_POSITION)
/* Menu object: the byte that blocks wheel input while an external action runs. */
#define TIO_MENU_EXTERNAL_ACTION_OFFSET 0x100u
/* Menu animation: frames per tile. */
#define TIO_STOCK_MENU_FRAMES_PER_TILE 30u
/* Menu animation: the frame of tile 0. */
#define TIO_STOCK_MENU_FIRST_FRAME 15u

/* Launcher, view manager, LVGL timer, LVGL event, keys and encoder. */
/* Launcher object: the view manager it owns. */
#define TIO_STOCK_LAUNCHER_MANAGER 0x15cu
/* View manager: the carousel menu object. */
#define TIO_STOCK_MANAGER_MENU 0x10u
/* View manager: its state word. */
#define TIO_STOCK_MANAGER_STATE 0x1cu
/* View manager: the return word; stock stores 1 there before it leaves the app list for the board, and its appear step
   reads it. */
#define TIO_STOCK_MANAGER_RETURN_HOME 0x38u
/* LVGL timer: the callback. */
#define TIO_STOCK_TIMER_CB 0x8u
/* LVGL timer: the user data. */
#define TIO_STOCK_TIMER_USER 0xcu
/* Service registry value (a service object, the result of the registry find): its state store, NULL until the service's
 * start creates it (TMG23 R6). */
#define TIO_STOCK_SERVICE_STORE 0x14u
/* Recorder service state store: the state byte (1 recording, 2 paused, 3 stopped) (TMG23 R6). */
#define TIO_STOCK_RECORDER_STATE 0x8u
/* LVGL event: the event code (16 bits). */
#define TIO_STOCK_EVENT_CODE 0x8u
/* LVGL event: the parameter pointer. */
#define TIO_STOCK_EVENT_PARAM 0x10u
/* LVGL event: the key event code. */
#define TIO_STOCK_EVENT_KEY 0xeu
/* Key id: the confirm key that key events carry. */
#define TIO_STOCK_KEY_CONFIRM 0x3au
/* Key id: the back key that key events carry. */
#define TIO_STOCK_KEY_BACK 0x3bu
/* Key id: the knob's step forward, as a focused object in editing mode gets it (LVGL's right key). */
#define TIO_STOCK_KEY_RIGHT 0x13u
/* Key id: the knob's step back (LVGL's left key). */
#define TIO_STOCK_KEY_LEFT 0x14u
/* Encoder input driver: the step count (16 bits, signed). */
#define TIO_STOCK_ENCODER_STEP 0x6u
/* Encoder input driver: nonzero when the wheel direction is reversed (a byte). */
#define TIO_STOCK_ENCODER_REVERSE 0x9u
/* LVGL event: the code sent to an object, and to each of its children, as it is deleted. */
#define TIO_STOCK_EVENT_DELETE 0x24u
/* LVGL object flag: hidden (the stock menu's hide sets it on its root, its show clears it). */
#define TIO_STOCK_OBJ_FLAG_HIDDEN 1u
/* LVGL object: its special attributes (children list), NULL until the object has had a child. */
#define TIO_STOCK_OBJ_SPEC_ATTR 0x8u
/* LVGL special attributes: the children array, in creation order (the last child is drawn on top). */
#define TIO_STOCK_SPEC_CHILDREN 0x0u
/* LVGL special attributes: the child count (16 bits). */
#define TIO_STOCK_SPEC_CHILD_CNT 0x2cu
/* View manager: the state value while the carousel menu is open. */
#define TIO_STOCK_MANAGER_MENU_OPEN 1u
/* Neck-monitor RPMsg envelope (both directions to the Bluetooth core): the u16 message type (stock switches on its low
   byte) and the u32 payload length after it; the payload follows the 8-byte header. */
#define TIO_STOCK_NECK_MSG_TYPE 0x0u
#define TIO_STOCK_NECK_MSG_LEN 0x4u
/* Focus mode ("Do Not Disturb") manager: its overlay view object. */
#define TIO_STOCK_FOCUS_MGR_OVERLAY 0x4u
/* Focus mode overlay view: its LVGL root object (on the sys layer). */
#define TIO_STOCK_FOCUS_OVERLAY_ROOT 0x4u
/* Focus mode overlay view: the text label of each page (an LVGL label; NULL until the page builder makes the pages, zeroed
   by the constructor). Page 0, focus mode switched on. */
#define TIO_STOCK_FOCUS_OVERLAY_LABEL_ON 0x30u
/* Focus mode overlay view: the label of page 1, the hint shown when the display wakes while focus mode is on. */
#define TIO_STOCK_FOCUS_OVERLAY_LABEL_WAKE 0x34u
/* Focus mode overlay view: the first label of page 3, shown while the knob is held to leave focus mode. */
#define TIO_STOCK_FOCUS_OVERLAY_LABEL_HOLD 0x38u
/* Focus mode overlay view: the second label of page 3, shown while the phone switches focus mode off. */
#define TIO_STOCK_FOCUS_OVERLAY_LABEL_REMOTE 0x3cu
/* Focus mode overlay view: the label of page 4, focus mode switched off. */
#define TIO_STOCK_FOCUS_OVERLAY_LABEL_OFF 0x40u
/* Focus mode overlay view: the label of page 2, the hint that focus mode must be left from the phone. */
#define TIO_STOCK_FOCUS_OVERLAY_LABEL_PHONE 0x44u
/* Focus mode overlay view: its lottie object (the moon and the hold progress), NULL until the lottie is created. */
#define TIO_STOCK_FOCUS_OVERLAY_LOTTIE 0x54u
/* Focus mode overlay view: the lottie data pointer the pack loader returned (kept until the overlay is torn down). */
#define TIO_STOCK_FOCUS_OVERLAY_LOTTIE_DATA 0x58u
/* Notification page (the singleton the knob paging reads; TMG23): its root object, the card object's parent. */
#define TIO_STOCK_NOTIF_CARD_ROOT 0x8u
/* Notification page: nonzero while the page is shown (a byte; zero from the constructor, cleared by the final hide). */
#define TIO_STOCK_NOTIF_CARD_SHOWN 0xcu
/* Notification page: the NotificationService it reports to (zeroed when the page is destroyed). */
#define TIO_STOCK_NOTIF_CARD_SERVICE 0x10u
/* Notification page: the focusable card object (made when the page is built). */
#define TIO_STOCK_NOTIF_CARD_OBJ 0x48u
/* Notification page: nonzero while its item copy holds an item (a byte). */
#define TIO_STOCK_NOTIF_CARD_VALID 0x60u
/* Notification page: the item's kind (a byte): 1 a notification, 2 a suggestion. */
#define TIO_STOCK_NOTIF_CARD_KIND 0x61u
/* Notification page: nonzero while the item has the reply bar (a byte). */
#define TIO_STOCK_NOTIF_CARD_REPLY 0x10cu
/* Notification page: the content container (hidden for a suggestion and for the flight widget's card). */
#define TIO_STOCK_NOTIF_CARD_CONTENT 0x1e4u
/* Notification page: the body text label. */
#define TIO_STOCK_NOTIF_CARD_BODY 0x1fcu
/* NotificationService: its display timer (an LVGL timer; NULL while none runs, cleared when a hide starts). */
#define TIO_STOCK_NOTIF_SVC_DISPLAY_TIMER 0x94u
/* NotificationService: the focusTime setting in seconds (a byte), the display time after a knob step on the card. */
#define TIO_STOCK_NOTIF_SVC_FOCUS_SECONDS 0x2du
/* LVGL label long mode: wrap (lines break, nothing is cut). */
#define TIO_STOCK_LABEL_LONG_WRAP 0u
/* LVGL label long mode: dots (the text is cut at the label's height with "..."). */
#define TIO_STOCK_LABEL_LONG_DOT 1u

/* LVGL global, draw units, display and layers. */
/* LVGL global: the head of the draw-unit list. */
#define TIO_STOCK_LVGL_DRAW_UNITS 0x124u
/* Draw unit: the next draw unit. */
#define TIO_STOCK_DRAW_UNIT_NEXT 0x0u
/* Draw unit: the dispatch callback. */
#define TIO_STOCK_DRAW_UNIT_DISPATCH 0xcu
/* Draw unit: the task it is drawing. */
#define TIO_STOCK_DRAW_UNIT_TASK 0x18u
/* Draw unit: size of a draw unit. */
#define TIO_STOCK_DRAW_UNIT_BYTES 0x20u
/* Display: the head of its layer list. */
#define TIO_STOCK_DISPLAY_LAYERS 0x2a0u
/* Layer: the next layer. */
#define TIO_STOCK_LAYER_NEXT 0x40u
/* Layer: the head of its draw-task list. */
#define TIO_STOCK_LAYER_TASKS 0x38u
/* LVGL global: memory in use. */
#define TIO_STOCK_LVGL_MEM_USED 0x1bcu
/* LVGL global: peak memory in use. */
#define TIO_STOCK_LVGL_MEM_PEAK 0x1c0u
/* Display: the active screen object slot. */
#define TIO_STOCK_DISPLAY_SCREEN 0x2b0u
/* Display: the top layer object slot. */
#define TIO_STOCK_DISPLAY_TOP 0x2c0u
/* Display: the sys layer object slot. */
#define TIO_STOCK_DISPLAY_SYS 0x2c4u

/* LVGL indev data (lv_indev_data_t) as the RayNeo keypad and wheel read callbacks fill it, and the wheel driver ctx. */
/* Indev data: the key (u32). */
#define TIO_STOCK_INDEV_DATA_KEY 0x8u
/* Indev data: the encoder step (i16). */
#define TIO_STOCK_INDEV_DATA_ENC_DIFF 0x10u
/* Indev data: pressed or released (u8). */
#define TIO_STOCK_INDEV_DATA_STATE 0x12u
/* Indev data: read again before processing (u8). */
#define TIO_STOCK_INDEV_DATA_CONTINUE 0x13u
/* Wheel driver ctx (the indev driver data): the wheel topic fd (int). */
#define TIO_STOCK_WHEEL_FD 0x0u

/* LVGL image decoder descriptor (filled by the decoder open function) and image decoder. */
/* Image decoder descriptor: its size. */
#define TIO_STOCK_IMAGE_DSC_BYTES 0x4cu
/* Image decoder descriptor: the decoder that open selected. */
#define TIO_STOCK_IMAGE_DSC_DECODER 0x0u
/* Image decoder descriptor: the colour format byte of the image header the decoder reported. */
#define TIO_STOCK_IMAGE_DSC_CF 0x21u
/* Image decoder descriptor: the image width (16 bits) in that header. */
#define TIO_STOCK_IMAGE_DSC_WIDTH 0x24u
/* Image decoder descriptor: the image height (16 bits) in that header. */
#define TIO_STOCK_IMAGE_DSC_HEIGHT 0x26u
/* Image decoder descriptor: the decoded image buffer. */
#define TIO_STOCK_IMAGE_DSC_DECODED 0x2cu
/* Image decoder: its name string. */
#define TIO_STOCK_IMAGE_DECODER_NAME 0x10u

/* LVGL font (lv_font_t), the font manager node that holds one, and the built-in plain-text (fmt_txt) font format. */
/* Font manager node: the LVGL font it holds. */
#define TIO_STOCK_FONT_NODE_FONT 0x78u
/* Font manager node: its font size in pixels (a byte). */
#define TIO_STOCK_FONT_NODE_SIZE 0x2du
/* Font manager: the regular style, the third argument of the node finder (it matches the node's style). */
#define TIO_STOCK_FONT_STYLE_REGULAR 0u
/* Font manager: the text font size in pixels, one of the sizes the getters keep a cached font for. */
#define TIO_STOCK_FONT_SIZE_TEXT 20u
/* Font manager: the title font size in pixels, one of the sizes the getters keep a cached font for. */
#define TIO_STOCK_FONT_SIZE_TITLE 24u
/* LVGL font: its size. */
#define TIO_STOCK_LV_FONT_BYTES 0x24u
/* LVGL font: the glyph descriptor callback. */
#define TIO_STOCK_LV_FONT_GET_GLYPH_DSC 0x0u
/* LVGL font: the glyph bitmap callback. */
#define TIO_STOCK_LV_FONT_GET_GLYPH_BITMAP 0x4u
/* LVGL font: the glyph release callback (NULL is allowed). */
#define TIO_STOCK_LV_FONT_RELEASE_GLYPH 0x8u
/* LVGL font: the line height in pixels (32 bits). */
#define TIO_STOCK_LV_FONT_LINE_HEIGHT 0xcu
/* LVGL font: the baseline in pixels above the bottom of the line (32 bits). */
#define TIO_STOCK_LV_FONT_BASE_LINE 0x10u
/* LVGL font: the byte holding the subpixel mode (bits 0 and 1) and the kerning-off bit (bit 2). */
#define TIO_STOCK_LV_FONT_FLAGS 0x14u
/* LVGL font: the underline position (a signed byte). */
#define TIO_STOCK_LV_FONT_UNDERLINE_POSITION 0x15u
/* LVGL font: the underline thickness (a signed byte). */
#define TIO_STOCK_LV_FONT_UNDERLINE_THICKNESS 0x16u
/* LVGL font: the format descriptor that its callbacks read. */
#define TIO_STOCK_LV_FONT_DSC 0x18u
/* LVGL font: the fallback font, asked for a glyph this font does not have. */
#define TIO_STOCK_LV_FONT_FALLBACK 0x1cu
/* LVGL font: the user data pointer. */
#define TIO_STOCK_LV_FONT_USER_DATA 0x20u
/* Plain-text font descriptor: the glyph record array. */
#define TIO_STOCK_FMT_TXT_GLYPH_DSC 0x4u
/* Plain-text font descriptor: the 16-bit field word (cmap count, bits per pixel, kern classes, bitmap format). */
#define TIO_STOCK_FMT_TXT_BITFIELD 0x12u
/* Plain-text glyph record: its size. */
#define TIO_STOCK_FMT_TXT_GLYPH_BYTES 8u
/* Plain-text glyph record: the box width in pixels (a byte). */
#define TIO_STOCK_FMT_TXT_GLYPH_BOX_W 0x4u
/* Plain-text glyph record: the box height in pixels (a byte). */
#define TIO_STOCK_FMT_TXT_GLYPH_BOX_H 0x5u

/* Light sensor sample: the light manager's cached copy that the latest-light getter (link.ld tio_light_latest) returns. */
/* Light sample: size of the sample the getter copies out. */
#define TIO_STOCK_LIGHT_SAMPLE_BYTES 0x10u
/* Light sample: the lux value (a float). */
#define TIO_STOCK_LIGHT_SAMPLE_LUX 0x8u

/* Message queue, queued message and file callback table. */
/* Message queue: the highest module id a send accepts (ids start at 1). */
#define TIO_STOCK_QUEUE_MODULE_MAX 20u
/* Message queue: the launcher module's id. */
#define TIO_STOCK_QUEUE_LAUNCHER 1u
/* Launcher message handler: number of message ids its dispatcher handles (1 to this value). */
#define TIO_STOCK_MESSAGE_ID_MAX 51u
/* Launcher message handler: the id of a raw phone-link payload message. */
#define TIO_STOCK_MESSAGE_RNLINK 1u
/* Queued message: the message id. */
#define TIO_STOCK_MESSAGE_ID 0x0u
/* Queued message: the data pointer. */
#define TIO_STOCK_MESSAGE_DATA 0x4u
/* Queued message: the data length. */
#define TIO_STOCK_MESSAGE_LENGTH 0x8u
/* Queued message: the release function for the data. Zero selects stock's deep-copy path: when data and length are
 * non-zero, the queue copies the data into its own allocation and frees that copy with its own release function.
 * Non-zero: the data pointer and this function are stored as given, with no copy. */
#define TIO_STOCK_MESSAGE_RELEASE 0x14u
/* File callback table: the receive callback. */
#define TIO_STOCK_FILE_CB_RECEIVE 0x18u

/* Phone link. */
/* Phone link: the connection status bit that the stock send requires (the query returns nonzero when it is set). */
#define TIO_STOCK_LINK_CONNECTED 0x80u
/* Phone link: the business id that stock registers its payload receive callbacks on and sends its own payloads with. */
#define TIO_STOCK_RNLINK_BUSINESS 15u

/* Flash dump (dump-v1): the file transfer messages, folders and device nodes it reads. */
/* File transfer message (decoded): its kind. */
#define TIO_STOCK_FILE_MSG_KIND 0xcu
/* File transfer message (decoded): the body pointer. */
#define TIO_STOCK_FILE_MSG_BODY 0x10u
/* File transfer message body, every kind: the uuid string pointer. */
#define TIO_STOCK_FILE_BODY_UUID 0xcu
/* Chunk request body: the chunk id. */
#define TIO_STOCK_FILE_REQ_ID 0x10u
/* Chunk request body: the start offset (64-bit). */
#define TIO_STOCK_FILE_REQ_START 0x18u
/* Chunk request body: the byte count. */
#define TIO_STOCK_FILE_REQ_SIZE 0x20u
/* File sender state: the byte that is set while stock sends a file. */
#define TIO_STOCK_FILE_SENDING 0x2b0u
/* Inode of a device node: the driver or device pointer. */
#define TIO_STOCK_INODE_DEVICE 0x10u
/* Folder entry: the type byte (the first byte) of a folder. */
#define TIO_STOCK_DIRENT_FOLDER 0x4u
/* Folder entry: the name. */
#define TIO_STOCK_DIRENT_NAME 0x1u
/* File status: the size in bytes (64-bit). */
#define TIO_STOCK_STAT_BYTES 0x20u

#if TIO_STOCK_QUEUE_LAUNCHER < 1 || TIO_STOCK_QUEUE_LAUNCHER > TIO_STOCK_QUEUE_MODULE_MAX
#error stock_layout.h: the launcher queue id is outside stock's module range
#endif
#endif
