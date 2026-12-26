#ifndef LOOM_HOST_H
#define LOOM_HOST_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __ANDROID__
void loom_android_log(const char *_Nonnull text);
void loom_android_ime_state(uint64_t session, uint32_t flags, int32_t limit, const char *_Nonnull text, int32_t sel_start, int32_t sel_end, int32_t comp_start, int32_t comp_end, uint64_t commits, uint64_t ack_seq, bool restart);
uint32_t loom_android_ime_text_len(void);
uint8_t loom_android_ime_text_byte(uint32_t index);
#endif

typedef struct {
    float x, y, w, h;
    bool found;
} LoomHostRect;

typedef struct {
    float x, y, w, h;
    uint32_t role, flags;
    double value, low, high, jump;
} LoomAccessNode;
typedef struct {
    float x, y, w, h;
    uint32_t flags;
} LoomAccessRun;

typedef struct {
    uint32_t start, length;
    float advance;
    bool rtl, color;
} LoomTextCluster;
typedef struct {
    float ascent, descent, cap_height, x_height;
} LoomTextFace;
typedef struct {
    float x, y, width, height;
} LoomTextInk;
LoomTextInk loom_text_ink(uint32_t id, uint32_t line);
typedef struct {
    float left, right, gap;
} LoomTextExtent;
uint32_t loom_text_shape(const char *_Nonnull text, const char *_Nonnull family, float size, float weight, uint32_t flags, float kern);
LoomTextCluster loom_text_cluster(uint32_t index);
uint32_t loom_text_breaks(const char *_Nonnull text);
uint32_t loom_text_break(uint32_t index);
void loom_text_features(uint32_t set, const char *_Nonnull tags);
LoomTextFace loom_text_face(const char *_Nonnull family, float size, float weight, uint32_t flags);
typedef struct {
    float left, right;
    uint32_t start, glyphs;
    bool backwards, emoji;
} LoomTextGlyph;
bool loom_ink_begin(void);
void loom_ink_end(void);
void loom_text_begin(void);
void loom_text_span(const char *_Nonnull text, const char *_Nonnull family, float size, float weight, uint32_t flags, uint32_t color, float gap, float kern);
void loom_text_attachment(const char *_Nonnull text, float size, float width, float gap);
void loom_text_base(const char *_Nonnull family, float size, float weight, uint32_t flags, uint32_t color);
void loom_text_line(uint32_t start, uint32_t end, bool truncated, uint32_t head, uint32_t tail);
uint32_t loom_text_end(void);
void loom_text_free(uint32_t id);
float loom_text_ascent(uint32_t id);
float loom_text_descent(uint32_t id);
float loom_text_line_width(uint32_t id, uint32_t line);
float loom_text_x(uint32_t id, uint32_t line, uint32_t byte);
LoomTextExtent loom_text_extent(uint32_t id, uint32_t line, uint32_t start, uint32_t end);
LoomTextGlyph loom_text_glyph(uint32_t id, uint32_t line, uint32_t byte);
uint32_t loom_text_byte(uint32_t id, uint32_t line, float x);
typedef struct {
    uint32_t id;
    uint32_t count;
} LoomTextPiece;

typedef struct {
    uint32_t line;
    float left;
    float right;
} LoomTextPass;

LoomTextPiece loom_text_piece(uint32_t id, uint32_t start, uint32_t end, bool token);
LoomTextPass loom_text_pass(uint32_t id, uint32_t index);
bool loom_text_right_to_left(uint32_t id, uint32_t line);
uint32_t loom_text_extents(uint32_t id, uint32_t line, uint32_t from, uint32_t to);
float loom_text_extent_edge(uint32_t id, uint32_t line, uint32_t from, uint32_t to, uint32_t index, bool end);
void loom_text_paint(uint32_t id, uint32_t line, float x, float baseline, float scale, float opacity, bool tinted, uint32_t color);

typedef struct { uint32_t start; uint32_t end; bool whole; bool cut; } LoomStretch;
uint32_t loom_replay_number(void);
void loom_record_begin(void);
LoomStretch loom_record_end(void);
LoomStretch loom_replay(uint32_t number, uint32_t start, uint32_t end, float dx, float dy);
void loom_clip_push(float x, float y, float w, float h);
void loom_clip_pop(void);
void loom_smooth_corners(bool on);
bool loom_group_begin(float x, float y, float w, float h, bool clears);
void loom_group_next(void);
bool loom_group_end(uint32_t kind, float opacity);
void loom_gradient(float angle);
void loom_gradient_stop(float at, uint32_t color);
#ifndef __ANDROID__
typedef struct {
    float cx, cy, rx, ry;
    float a, b, c, d, tx, ty;
    float width, height;
    float tl, tr, br, bl;
    float clip_tl, clip_tr, clip_br, clip_bl;
    bool transformed;
    float opacity;
} LoomConic;
bool loom_conic(float x, float y, float w, float h, LoomConic fill);
#endif
void loom_blend(uint32_t mode, bool linear);
typedef struct { float x, y, w, h; uint32_t color; } LoomSpeck;
typedef struct { const LoomSpeck *_Nonnull data; size_t length; } LoomSpecks;
void loom_specks(LoomSpecks specks);
static inline void loom_specks_paint(const LoomSpeck *_Nonnull specks, size_t count) {
    loom_specks((LoomSpecks){specks, count});
}
void loom_quad(float x, float y, float w, float h, float tl, float tr, float br, float bl, uint32_t color, float border, uint32_t border_color);
void loom_shadow(float x, float y, float w, float h, float tl, float tr, float br, float bl, float dx, float dy, float blur, float spread, bool inset, uint32_t color);
void loom_path_begin(void);
void loom_path_move(float x, float y);
void loom_path_line(float x, float y);
void loom_path_cubic(float ax, float ay, float bx, float by, float x, float y);
void loom_path_close(void);
typedef struct { double a, b, c, d, tx, ty; } LoomPathPlace;
typedef struct { const uint8_t *_Nonnull data; size_t length; } LoomVerbs;
typedef struct { const float *_Nonnull data; size_t length; } LoomPoints;
void loom_path_trace(LoomVerbs verbs, LoomPoints points, LoomPathPlace place);
static inline void loom_path_trace_part(const uint8_t *_Nonnull verbs, size_t verb, size_t verb_count, const float *_Nonnull points, size_t point, size_t point_count, LoomPathPlace place) {
    loom_path_trace((LoomVerbs){verbs + verb, verb_count}, (LoomPoints){points + point, point_count}, place);
}
void loom_path_dash(float length);
void loom_path_miter(float limit);
void loom_path_fill(uint32_t color, bool even_odd);
void loom_path_stroke(uint32_t color, float width, uint32_t cap, uint32_t join);
typedef struct { const uint32_t *_Nonnull data; size_t length; } LoomColors;
bool loom_path_cycle(LoomColors colors, double time, double every);
static inline bool loom_path_cycle_part(const uint32_t *_Nonnull colors, size_t start, size_t count, double time, double every) {
    return loom_path_cycle((LoomColors){colors + start, count}, time, every);
}
void loom_path_name(uint64_t name);
uint64_t loom_path_kept(void);
bool loom_path_again(uint64_t kept, uint32_t color);
typedef struct { float a, b, c, d, tx, ty; } LoomMatrix;
typedef struct {
    LoomMatrix matrix;
    float from_x, from_y, from_radius, to_x, to_y, to_radius;
    uint32_t spread;
    bool radial;
} LoomShade;
typedef struct { float width, miter, offset; uint32_t cap, join; } LoomStroke;
typedef struct { uint8_t *_Nonnull data; size_t length; } LoomMaskBuffer;
typedef struct { double *_Nonnull data; size_t length; } LoomSeconds;
bool loom_drawing_begin(uint32_t width, uint32_t height);
void loom_drawing_place(LoomMatrix matrix);
void loom_drawing_shade(LoomShade shade);
void loom_drawing_clip(bool even_odd);
void loom_drawing_open_group(float opacity, bool clipped);
void loom_drawing_close_group(void);
void loom_drawing_fill(uint32_t color, bool even_odd);
void loom_drawing_stroke(uint32_t color, LoomStroke stroke);
bool loom_drawing_end(uint64_t key, uint32_t tint);
bool loom_drawing_read(LoomMaskBuffer bgra);
static inline bool loom_drawing_copy(uint8_t *_Nonnull data, size_t length) {
    return length > 0 && loom_drawing_read((LoomMaskBuffer){data, length});
}
typedef struct { uint32_t x, y, width, height; } LoomDrawingArea;
bool loom_drawing_group_read(LoomDrawingArea area, LoomMaskBuffer bgra);
bool loom_drawing_group_write(LoomDrawingArea area, LoomMaskBuffer bgra);
static inline bool loom_drawing_group_copy(LoomDrawingArea area, uint8_t *_Nonnull data, size_t length) {
    return length > 0 && loom_drawing_group_read(area, (LoomMaskBuffer){data, length});
}
static inline bool loom_drawing_group_put(LoomDrawingArea area, uint8_t *_Nonnull data, size_t length) {
    return length > 0 && loom_drawing_group_write(area, (LoomMaskBuffer){data, length});
}
bool loom_drawing_paint(uint64_t key, float x, float y, float w, float h, float ix, float iy, float iw, float ih, float tl, float tr, float br, float bl, float opacity);
void loom_cursor(uint32_t kind);
void loom_cursor_ask(uint32_t kind);
void loom_cursor_hold(uint32_t kind);
void loom_cursor_release(void);
void loom_cursor_visible(bool visible);
typedef struct { float dx, dy; } LoomPointerMove;
bool loom_pointer_lock(void);
bool loom_pointer_locked(void);
LoomPointerMove loom_pointer_move(void);
void loom_pointer_unlock(void);
enum {
    LOOM_CURSOR_ARROW = 0,
    LOOM_CURSOR_POINTING_HAND,
    LOOM_CURSOR_I_BEAM,
    LOOM_CURSOR_RESIZE_LEFT_RIGHT,
    LOOM_CURSOR_RESIZE_UP_DOWN,
    LOOM_CURSOR_OPEN_HAND,
    LOOM_CURSOR_CLOSED_HAND,
    LOOM_CURSOR_CROSSHAIR,
    LOOM_CURSOR_NOT_ALLOWED,
    LOOM_CURSOR_DRAG_COPY,
    LOOM_CURSOR_CONTEXTUAL_MENU,
    LOOM_CURSOR_RESIZE_NWSE,
    LOOM_CURSOR_RESIZE_NESW,
    LOOM_CURSOR_RESIZE_LEFT,
    LOOM_CURSOR_RESIZE_RIGHT,
    LOOM_CURSOR_RESIZE_UP,
    LOOM_CURSOR_RESIZE_DOWN,
    LOOM_CURSOR_I_BEAM_VERTICAL,
    LOOM_CURSOR_DRAG_LINK,
};

typedef struct { const uint8_t *_Nonnull data; size_t length; } LoomGlassProgram;
typedef struct {
    int32_t x, y;
    uint32_t width, height;
    float advance;
} LoomLabelMask;
bool loom_glass_supported(void);
bool loom_renderer_is_software(void);
bool loom_glass(LoomGlassProgram program);
bool loom_glass_content_begin(void);
bool loom_glass_content_end(float x, float y, uint32_t width, uint32_t height);
bool loom_glass_content_read(LoomMaskBuffer rgba);
bool loom_glass_content_apply(LoomGlassProgram program);
static inline bool loom_glass_content_copy(uint8_t *_Nonnull data, size_t length) {
    return length > 0 && loom_glass_content_read((LoomMaskBuffer){data, length});
}
static inline bool loom_glass_content_paint(const uint8_t *_Nonnull data, size_t length) {
    return length >= 32 && loom_glass_content_apply((LoomGlassProgram){data, length});
}
LoomLabelMask loom_label_mask(const char *_Nonnull text, const char *_Nonnull family, float size, float weight, uint32_t flags, float scale, float x, float y, bool light);
bool loom_label_mask_read(LoomMaskBuffer pixels);
static inline bool loom_glass_paint(const uint8_t *_Nonnull data, size_t length) {
    return length >= 32 && loom_glass((LoomGlassProgram){data, length});
}
static inline bool loom_label_mask_copy(uint8_t *_Nonnull data, size_t length) {
    return length > 0 && loom_label_mask_read((LoomMaskBuffer){data, length});
}

void loom_fill_begin(float x, float y, float w, float h);
void loom_fill_pass(float across, float down, uint32_t flags, float x, float y, float w, float h, float sx, float sy);
bool loom_fill_end(float x, float y, float w, float h, float tl, float tr, float br, float bl, float opacity, float width, float height);
void loom_shader_argument(float x, float y, float z, float w);
bool loom_shader_paint(uint32_t kind, float time, float x, float y, float w, float h, float ix, float iy, float iw, float ih, float tl, float tr, float br, float bl, float opacity);

typedef struct { const uint32_t *_Nonnull data; size_t length; } LoomProgramWords;
uint32_t loom_program_open(LoomProgramWords words);
static inline uint32_t loom_program_load(const uint32_t *_Nonnull words, size_t count) {
    return loom_program_open((LoomProgramWords){words, count});
}
void loom_program_close(uint32_t program);
float loom_program_cost(uint32_t program);
float loom_program_work_done(uint32_t program, uint32_t columns, uint32_t rows);
typedef struct { const uint8_t *_Nonnull data; size_t length; } LoomTextureBytes;
typedef struct { const float *_Nonnull data; size_t length; } LoomTextureNumbers;
bool loom_program_picture(uint32_t program, float time, float across, float down, uint32_t columns, uint32_t height, uint32_t top, LoomTextureBytes before, uint32_t before_columns, bool covers, LoomMaskBuffer bgra);
static inline bool loom_program_draw(uint32_t program, float time, float across, float down, uint32_t columns, uint32_t height, uint32_t top, const uint8_t *_Nonnull before, size_t before_length, uint32_t before_columns, bool covers, uint8_t *_Nonnull data, size_t length) {
    return length > 0 && loom_program_picture(program, time, across, down, columns, height, top, (LoomTextureBytes){before, before_length}, before_columns, covers, (LoomMaskBuffer){data, length});
}
void loom_program_input(uint32_t slot, uint32_t texture, uint32_t wrap, bool linear);
bool loom_program_blur(float across, float down, LoomTextureNumbers pass, uint32_t columns, LoomTextureBytes before, uint32_t before_columns, LoomMaskBuffer bgra);
static inline bool loom_program_soften(float across, float down, const float *_Nonnull pass, size_t count, uint32_t columns, const uint8_t *_Nonnull before, size_t before_length, uint32_t before_columns, uint8_t *_Nonnull data, size_t length) {
    return length > 0 && loom_program_blur(across, down, (LoomTextureNumbers){pass, count}, columns, (LoomTextureBytes){before, before_length}, before_columns, (LoomMaskBuffer){data, length});
}
uint32_t loom_texture_open(uint32_t columns, uint32_t rows, LoomTextureBytes bgra, LoomTextureNumbers numbers, bool is_reduced);
static inline uint32_t loom_texture_load(uint32_t columns, uint32_t rows, const uint8_t *_Nonnull bgra, size_t length, const float *_Nonnull numbers, size_t count, bool is_reduced) {
    return loom_texture_open(columns, rows, (LoomTextureBytes){bgra, length}, (LoomTextureNumbers){numbers, count}, is_reduced);
}
void loom_texture_close(uint32_t texture);
typedef struct { float r, g, b, a; } LoomTexel;
LoomTexel loom_texture_sample(uint32_t texture, uint32_t wrap, bool linear, float x, float y, float level);

uint32_t loom_image_open(const char *_Nonnull path);
typedef struct { const uint8_t *_Nonnull data; size_t length; } LoomImageBytes;
typedef struct { uint32_t id; uint64_t ticket; } LoomLottieImage;
typedef struct { uint32_t id; float w, h; } LoomSymbolImage;
LoomSymbolImage loom_image_symbol(const char *_Nonnull name, float points, float weight, float scale, bool fills_pixels);
void loom_image_symbol_close(uint32_t id);
size_t loom_image_lottie_limit(void);
LoomLottieImage loom_image_open_lottie(LoomImageBytes json);
bool loom_image_lottie_exists(LoomLottieImage image);
void loom_image_close_lottie(LoomLottieImage image);
static inline LoomLottieImage loom_image_load_lottie(const uint8_t *_Nonnull data, size_t length) {
    if (length == 0) return (LoomLottieImage){0, 0};
    return loom_image_open_lottie((LoomImageBytes){data, length});
}
uint32_t loom_image_create(void);
bool loom_image_push(uint32_t id, uint32_t width, uint32_t height, LoomImageBytes rgba);
static inline bool loom_image_show(uint32_t id, uint32_t width, uint32_t height, const uint8_t *_Nonnull rgba, size_t length) {
    return loom_image_push(id, width, height, (LoomImageBytes){rgba, length});
}
bool loom_image_push_rows(uint32_t id, uint32_t width, uint32_t height, uint32_t stride, LoomImageBytes bgra);
static inline bool loom_image_show_rows(uint32_t id, uint32_t width, uint32_t height, uint32_t stride, const uint8_t *_Nonnull bgra, size_t length) {
    return loom_image_push_rows(id, width, height, stride, (LoomImageBytes){bgra, length});
}
void loom_image_close(uint32_t id);
uint32_t loom_image_keep(uint32_t id, uint32_t tint);
uint32_t loom_image_stamp(uint32_t id);
uint64_t loom_image_session(void);
uint32_t loom_image_state(uint32_t id);
uint32_t loom_image_width(uint32_t id);
uint32_t loom_image_height(uint32_t id);
bool loom_image_frame_starts(uint32_t id, LoomSeconds seconds);
static inline bool loom_image_frame_starts_copy(uint32_t id, double *_Nonnull data, size_t length) {
    return length > 0 && loom_image_frame_starts(id, (LoomSeconds){data, length});
}
double loom_image_duration(uint32_t id);
uint32_t loom_image_frame_count(uint32_t id);
bool loom_image_read(uint32_t id, LoomMaskBuffer bgra);
bool loom_image_visible(uint32_t id);
static inline bool loom_image_copy(uint32_t id, uint8_t *_Nonnull data, size_t length) {
    return length > 0 && loom_image_read(id, (LoomMaskBuffer){data, length});
}
bool loom_image_paint(uint32_t id, double time, float x, float y, float w, float h, float ix, float iy, float iw, float ih, float tl, float tr, float br, float bl, uint32_t tint, float opacity, float grows);
bool loom_image_blur(uint32_t id, double time, float x, float y, float w, float h, float ix, float iy, float iw, float ih, float vx, float vy, float vw, float vh, float tl, float tr, float br, float bl, float sigma, uint32_t tint, float opacity);
typedef struct { const uint8_t *_Nonnull data; size_t length; } LoomPixels;
typedef struct { uint32_t id; uint64_t ticket; } LoomDerivedImage;
uint32_t loom_image_from(LoomPixels bgra, uint32_t width);
LoomDerivedImage loom_image_derive(LoomPixels bgra, uint32_t width);
bool loom_image_derived_exists(LoomDerivedImage image);
void loom_image_close_derived(LoomDerivedImage image);
uint32_t loom_image_lottie_sample(LoomLottieImage image, LoomPixels bgra, uint32_t width);
static inline uint32_t loom_image_lottie_sample_made(LoomLottieImage image, const uint8_t *_Nonnull data, size_t length, uint32_t width) {
    return length > 0 ? loom_image_lottie_sample(image, (LoomPixels){data, length}, width) : 0;
}
static inline uint32_t loom_image_made(const uint8_t *_Nonnull data, size_t length, uint32_t width) {
    return length > 0 ? loom_image_from((LoomPixels){data, length}, width) : 0;
}
static inline LoomDerivedImage loom_image_derived_made(const uint8_t *_Nonnull data, size_t length, uint32_t width) {
    return length > 0 ? loom_image_derive((LoomPixels){data, length}, width) : (LoomDerivedImage){0, 0};
}
bool loom_pattern_paint(uint32_t id, uint32_t mode, bool linear, float x, float y, float w, float h, float tx, float ty, float tw, float th, uint32_t columns, float tl, float tr, float br, float bl, float opacity);
typedef struct { float blur, saturation, brightness, edge, opacity; uint32_t tone, darken, tint; } LoomBackdrop;
typedef struct { const float *_Nonnull data; size_t length; } LoomLevels;
bool loom_backdrop(float x, float y, float w, float h, float tl, float tr, float br, float bl, LoomBackdrop look, LoomLevels levels);
static inline bool loom_backdrop_paint(float x, float y, float w, float h, float tl, float tr, float br, float bl, LoomBackdrop look, const float *_Nonnull levels, size_t count) {
    return loom_backdrop(x, y, w, h, tl, tr, br, bl, look, (LoomLevels){levels, count});
}
void loom_blur_begin(void);
bool loom_blur_end(float sigma);
bool loom_still_begin(float sigma, float w, float h, float scale, float x, float y);
bool loom_still_end(float sigma, float scale, float x, float y, float opacity);
void loom_round_begin(void);
void loom_round_end(float x, float y, float w, float h, float tl, float tr, float br, float bl, bool smooth);
bool loom_fade_begin(void);
bool loom_fade_end(float opacity);
bool loom_mix_end(uint32_t mode, bool linear, float opacity);
bool loom_cross_end(float progress);
void loom_shade_begin(void);
bool loom_shade_end(float dx, float dy, float sigma, uint32_t color);
void loom_snapshot_begin(void);
bool loom_snapshot_end(uint32_t image, float x, float y, float w, float h);
bool loom_turn_begin(void);
void loom_turn_clip(float x, float y, float w, float h, float tl, float tr, float br, float bl);
void loom_turn_depth(float p, float q, float r);
bool loom_turn_end(float a, float b, float c, float d, float tx, float ty, float opacity);
typedef struct { uint32_t state, width, height; } LoomPanel;
void loom_panel_begin(float width, float height);
LoomPanel loom_panel_end(uint32_t id, float resolution);
bool loom_panel_read(uint32_t id, LoomMaskBuffer rgba);
static inline bool loom_panel_copy(uint32_t id, void *_Nonnull data, size_t length) {
    return length > 0 && loom_panel_read(id, (LoomMaskBuffer){(uint8_t *)data, length});
}
void loom_panel_close(uint32_t id);
typedef struct { const float *_Nonnull data; size_t length; } LoomBendValues;
void loom_reveal_begin(void);
bool loom_reveal_end(float w, float h, float radius, bool inverted, float a, float b, float c, float d, float x, float y);
void loom_bend_begin(void);
bool loom_bend_end(float height, float fade, float above, LoomBendValues geometry, LoomBendValues alphas);
static inline bool loom_bend_finish(float height, float fade, float above, const float *_Nonnull geometry, size_t count, const float *_Nonnull alphas, size_t stops) {
    return loom_bend_end(height, fade, above, (LoomBendValues){geometry, count}, (LoomBendValues){alphas, stops});
}
void loom_effect_begin(float x, float y, float w, float h, float reach);
void loom_effect_pass(float across, float down, uint32_t flags, float x, float y, float w, float h);
bool loom_effect_end(uint32_t kind, float time, float x, float y, float w, float h, float across, float down, LoomBendValues starts, uint32_t columns);
static inline bool loom_effect_finish(uint32_t kind, float time, float x, float y, float w, float h, float across, float down, const float *_Nonnull starts, size_t count, uint32_t columns) {
    return loom_effect_end(kind, time, x, y, w, h, across, down, (LoomBendValues){starts, count}, columns);
}
bool loom_pixels_paint(LoomPixels bgra, uint32_t width, float x, float y, float w, float h, float ix, float iy, float iw, float ih, float tl, float tr, float br, float bl, float opacity);
static inline bool loom_pixels_draw(const uint8_t *_Nonnull data, size_t length, uint32_t width, float x, float y, float w, float h, float ix, float iy, float iw, float ih, float tl, float tr, float br, float bl, float opacity) {
    return length > 0 && loom_pixels_paint((LoomPixels){data, length}, width, x, y, w, h, ix, iy, iw, ih, tl, tr, br, bl, opacity);
}

bool loom_host_run(const char *_Nonnull title, float width, float height,
                   void (*_Nonnull frame)(float width, float height, float scale, double time),
                   void (*_Nonnull mouse)(uint32_t kind, float x, float y, uint32_t button, uint32_t clicks, uint32_t modifiers),
                   void (*_Nonnull scroll)(float x, float y, float dx, float dy, bool precise),
                   void (*_Nonnull key)(uint32_t kind, uint32_t code, uint32_t modifiers));
void loom_host_identify(const char *_Nonnull id);
void loom_host_title(const char *_Nonnull text);
void loom_host_on_window(void (*_Nonnull shown)(uint32_t id), void (*_Nonnull closed)(uint32_t id));
void loom_host_open_window(uint32_t id, const char *_Nonnull title, float width, float height);
void loom_host_close_window(uint32_t id);
void loom_host_on_close(bool (*_Nonnull ask)(uint32_t id));
typedef struct { uint32_t state; float x, y, width, height; } LoomWindowPlace;
void loom_host_on_place(void (*_Nonnull changed)(LoomWindowPlace place));
void loom_host_on_corner(void (*_Nonnull moved)(float x, float y));
void loom_host_place_window(uint32_t id, LoomWindowPlace place);
void loom_host_float_window(uint32_t id);
void loom_host_free_window(uint32_t id);
void loom_host_takes_mouse(bool takes);
void loom_host_reframe_window(uint32_t id, LoomWindowPlace place);
void loom_host_limit_window(uint32_t id, float width, float height);
void loom_host_scale_window(uint32_t id, float scale);
void loom_host_cover_title_bar(uint32_t id, float x, float y);
void loom_host_move_window(uint32_t clicks);
float loom_host_frame_inset(const char *_Nonnull title, uint32_t color);
void loom_host_full_screen(uint32_t wanted);
uint32_t loom_host_select_window(uint32_t id);
bool loom_host_capture(const char *_Nonnull path, float width, float height, float scale,
                       void (*_Nonnull frame)(float width, float height, float scale, double time),
                       void (*_Nonnull mouse)(uint32_t kind, float x, float y, uint32_t button, uint32_t clicks, uint32_t modifiers),
                       void (*_Nonnull scroll)(float x, float y, float dx, float dy, bool precise),
                       void (*_Nonnull key)(uint32_t kind, uint32_t code, uint32_t modifiers),
                       bool (*_Nonnull step)(uint32_t index));
void loom_host_text_input(void (*_Nonnull edit)(uint32_t kind, uint32_t session, uint32_t start, uint32_t end, const char *_Nonnull text, uint32_t selected_start, uint32_t selected_end),
                          LoomHostRect (*_Nonnull rect)(uint32_t session, uint32_t start, uint32_t end),
                          uint32_t (*_Nonnull index)(uint32_t session, float x, float y));
void loom_host_field(uint32_t session, const char *_Nonnull text, bool secure, uint32_t anchor, uint32_t caret, uint32_t marked_start, uint32_t marked_end, float x, float y, float w, float h);
void loom_host_send_text(uint32_t kind, const char *_Nonnull text, uint32_t start, uint32_t end);
void loom_host_on_tick(double (*_Nonnull tick)(void));
void loom_host_on_stage(void (*_Nonnull enter)(uint32_t stage));
void loom_host_stage(uint32_t stage);
void loom_host_stage_end(void);
void loom_host_graphics(void (*_Nonnull report)(const char *_Nonnull device, const char *_Nonnull driver, const char *_Nonnull version, const char *_Nonnull windows, bool software));
void loom_host_cut(uint32_t x, uint32_t y, uint32_t width, uint32_t height);
void loom_host_send_mouse(uint32_t kind, float x, float y, bool secondary, uint32_t clicks);
void loom_host_send_scroll(float x, float y, float dx, float dy);
void loom_host_send_swipe(float x, float y, float dx);
void loom_host_send_pinch(float x, float y, float scale);
void loom_host_send_files(float x, float y, const char *_Nonnull paths, bool released);
bool loom_host_send_key(const char *_Nonnull text, bool typed, bool held);
bool loom_host_send_key_up(const char *_Nonnull text);
void loom_host_access(void (*_Nonnull perform)(uint64_t id, uint32_t part, uint32_t action, double value, const char *_Nonnull text));
bool loom_access_active(void);
uint32_t loom_access_frame(void);
bool loom_access_screen_reader(void);
#ifdef __APPLE__
void loom_screen_reader_changed(bool running);
#endif
void loom_access_node(uint64_t id, uint32_t part, LoomAccessNode node, const char *_Nonnull label, const char *_Nonnull value, const char *_Nonnull help);
void loom_access_action(const char *_Nonnull name);
void loom_access_run(LoomAccessRun run);
void loom_access_character(uint8_t bytes, bool starts_word, float x, float width);
void loom_access_selection(uint32_t anchor_run, uint32_t anchor_character, uint32_t run, uint32_t character);
void loom_host_redraw(void);
void loom_host_drawing(void);
double loom_host_refresh(void);
void loom_host_redraw_window(uint32_t id);
bool loom_host_active(void);
bool loom_app_active(void);
bool loom_window_hidden(uint32_t id);
void loom_host_presence(void (*_Nonnull changed)(bool active, bool visible));
void loom_host_activate(void);
void loom_host_activate_main(void);
void loom_host_hide(void);
void loom_host_stay_in_tray(bool wanted);
void loom_host_attention(void);
void loom_host_wake(double seconds);
void loom_host_pace(double seconds);
void loom_host_link(double seconds);
void loom_host_shield(bool wanted);
#ifndef __ANDROID__
typedef struct { const float *_Nonnull data; size_t length; } LoomAudioSamples;
bool loom_audio_start(void (*_Nonnull fill)(uint32_t frames), void (*_Nonnull lost)(void));
void loom_audio_pause(void);
bool loom_audio_playing(void);
void loom_audio_push(LoomAudioSamples samples);
static inline void loom_audio_queue(const float *_Nonnull data, size_t length) {
    if (length > 0) { loom_audio_push((LoomAudioSamples){data, length}); }
}
#endif
#if defined(_WIN32) || (defined(__linux__) && !defined(__ANDROID__))
bool loom_assistive_screen_reader(void);
bool loom_assistive_observe(void (*_Nonnull changed)(void));
void loom_assistive_stop(void);
typedef struct { uint8_t bytes[16]; } LoomLocalAddress;
LoomLocalAddress loom_local_address(void);
void loom_window_icon_push(uint32_t width, uint32_t height, LoomImageBytes rgba);
static inline void loom_window_icon(uint32_t width, uint32_t height, const uint8_t *_Nonnull rgba, size_t length) {
    loom_window_icon_push(width, height, (LoomImageBytes){rgba, length});
}
typedef struct { uint32_t width, height, rotation; bool bt601, full; int64_t time; } LoomCameraFrame;
#ifdef _WIN32
void loom_camera_start(uint32_t id, const char *_Nonnull link, bool (*_Nonnull active)(uint32_t), void (*_Nonnull frame)(uint32_t, LoomCameraFrame), void (*_Nonnull finish)(uint32_t, uint32_t));
typedef struct {
    uint64_t window;
    uint32_t device, width, height;
    double frames_per_second;
    bool cursor;
} LoomScreenShare;
bool loom_screen_share_answers(uint64_t window, uint32_t milliseconds);
bool loom_screen_share_start(uint32_t id, LoomScreenShare share, bool (*_Nonnull active)(uint32_t), void (*_Nonnull frame)(uint32_t, LoomCameraFrame), void (*_Nonnull finish)(uint32_t, uint32_t));
#else
bool loom_camera_pipewire(void);
uint32_t loom_camera_run(uint32_t id, uint32_t node, bool direct, bool (*_Nonnull active)(uint32_t), void (*_Nonnull frame)(uint32_t, LoomCameraFrame));
#endif
bool loom_camera_read(LoomMaskBuffer pixels);
static inline bool loom_camera_copy(uint8_t *_Nonnull data, size_t length) {
    return length > 0 && loom_camera_read((LoomMaskBuffer){data, length});
}
typedef struct { const uint8_t *_Nonnull ptr; size_t len; } LoomVideoPixels;
typedef struct { uint32_t width, height, turn, sound_rate, bit_rate; bool bt601, full_range; } LoomMovieFormat;
bool loom_movie_pixels(LoomVideoPixels planes, LoomMovieFormat format, LoomMaskBuffer rgba);
static inline bool loom_movie_still(const uint8_t *_Nonnull planes, size_t count, LoomMovieFormat format, uint8_t *_Nonnull rgba, size_t length) {
    return count > 0 && length > 0 && loom_movie_pixels((LoomVideoPixels){planes, count}, format, (LoomMaskBuffer){rgba, length});
}
typedef struct { const uint8_t *_Nonnull ptr; size_t len; } LoomSoundBytes;
bool loom_sound_audible(void);
void loom_sound_volume(uint32_t id, float volume);
void loom_sound_stop(uint32_t id);
bool loom_shortcuts_start(uint32_t id, void (*_Nonnull key)(uint32_t id, uint32_t key, uint32_t scan_code, uint32_t flags),
                          void (*_Nonnull button)(uint32_t id, uint32_t message, uint32_t data));
void loom_shortcuts_stop(uint32_t id);
uint32_t loom_shortcuts_scan_code(uint32_t key);
bool loom_shortcuts_key_down(uint32_t key);
#ifdef _WIN32
uint32_t loom_sound_open(float volume);
bool loom_sound_holds(uint32_t id);
void loom_sound_start(uint32_t id, LoomSoundBytes bytes);
void loom_sound_start_samples(uint32_t id, LoomAudioSamples samples, uint32_t channels, uint32_t rate, int32_t repeats);
static inline void loom_start_bytes(uint32_t id, const uint8_t *_Nonnull data, size_t length) {
    loom_sound_start(id, (LoomSoundBytes){data, length});
}
static inline void loom_start_samples(uint32_t id, const float *_Nonnull data, size_t length, uint32_t channels, uint32_t rate, int32_t repeats) {
    loom_sound_start_samples(id, (LoomAudioSamples){data, length}, channels, rate, repeats);
}
#else
int32_t loom_microphone_open(uint32_t id, int32_t number, void (*_Nonnull changed)(uint32_t id));
ptrdiff_t loom_microphone_read(uint32_t id, LoomMaskBuffer samples);
static inline ptrdiff_t loom_microphone_copy(uint32_t id, uint8_t *_Nonnull data, size_t length) {
    return length > 0 ? loom_microphone_read(id, (LoomMaskBuffer){data, length}) : 0;
}
void loom_microphone_close(uint32_t id);
uint32_t loom_sound_open(float volume);
void loom_sound_start(uint32_t id, LoomSoundBytes bytes, int32_t repeats);
static inline void loom_start_bytes(uint32_t id, const uint8_t *_Nonnull data, size_t length, int32_t repeats) {
    loom_sound_start(id, (LoomSoundBytes){data, length}, repeats);
}
#endif
#endif

void loom_host_attend(void (*_Nonnull work)(void));
void loom_host_signal(void);
bool loom_host_asks(void);
#if defined(__linux__) && !defined(__ANDROID__)
bool loom_host_watch_main_queue(void);
bool loom_host_main_queue_waits(void);
#endif
#ifdef _WIN32
#include <stddef.h>
void loom_host_run_main_queue(void);
bool loom_host_watch_main_queue(void (*_Nonnull filled)(void));
void loom_host_hold_main_queue(bool held);
typedef struct { uint8_t *_Nonnull data; size_t length; } LoomClipboardBuffer;
typedef struct { const uint8_t *_Nonnull data; size_t length; } LoomClipboardBytes;
typedef struct {
    int32_t left, top, right, bottom;
    int32_t work_left, work_top, work_right, work_bottom;
    uint32_t dpi, refresh;
    int32_t device;
    bool primary, active;
} LoomDisplay;
typedef struct {
    int32_t status, kind;
    double rate;
    int64_t position, end, minimum_seek, maximum_seek;
    bool next, previous;
} LoomTransport;
typedef struct { uint32_t connectivity, cost; bool known; } LoomNetwork;
typedef struct {
    uint32_t failure;
    double latitude, longitude, accuracy, altitude, altitude_accuracy, heading, speed;
    int64_t time;
} LoomPlace;
typedef struct { uint32_t accent; bool dark, animations, transparency, known; } LoomAppearance;
typedef struct { uint64_t written, size; uint32_t attributes; bool known; } LoomFileState;
typedef struct { uint32_t width, height; } LoomShellPicture;
typedef struct {
    uint64_t handle;
    uint32_t process;
    int32_t left, top, right, bottom;
    bool enabled, visible, cloaked, tool, topmost, top_level, minimized, last_active, owned, app;
} LoomProcessWindow;
bool loom_notify_icon_connect(void (*_Nonnull event)(uint32_t kind, uint32_t id, uint32_t code));
void loom_notify_icon_icon(const char *_Nonnull name);
void loom_notify_icon_tooltip(const char *_Nonnull text);
void loom_notify_icon_item(uint32_t depth, uint32_t command, uint32_t flags, const char *_Nonnull title);
bool loom_notify_icon_add(uint32_t id);
bool loom_notify_icon_modify(uint32_t id);
void loom_notify_icon_remove(uint32_t id);
bool loom_taskbar_badge(const char *_Nonnull text, const char *_Nonnull description);
void loom_taskbar_flash(uint32_t times);
void loom_window_icon_sender(void (*_Nonnull send)(uint64_t window, uint32_t size, uint64_t icon));
void loom_window_observe(void (*_Nonnull changed)(uint64_t window), void (*_Nonnull ending)(void));
void loom_workspace_observe(void (*_Nonnull sleeping)(bool sleeping));
void loom_session_observe(uint32_t id, void (*_Nonnull event)(uint32_t id, uint32_t kind, uint32_t value));
void loom_session_stop(void);
bool loom_workspace_reveal(const char *_Nonnull folder, const char *_Nonnull paths);
bool loom_workspace_open(const char *_Nonnull path);
bool loom_workspace_visit(const char *_Nonnull link, const char *_Nonnull program);
void loom_workspace_program(const char *_Nonnull scheme, void (*_Nonnull found)(const char *_Nonnull program));
bool loom_workspace_recycle(uint32_t id, const char *_Nonnull paths, void (*_Nonnull event)(uint32_t id, uint32_t kind, const char *_Nonnull text));
LoomFileState loom_file_state(const char *_Nonnull path);
LoomShellPicture loom_file_icon_picture(int32_t index, uint32_t side);
bool loom_thumbnail_start(uint32_t id, const char *_Nonnull path, int32_t side, int32_t flags, void (*_Nonnull reply)(uint32_t id, LoomShellPicture picture));
void loom_thumbnail_cancel(uint32_t id);
bool loom_picture_read(LoomClipboardBuffer bytes);
static inline bool loom_copy_picture(uint8_t *_Nonnull data, size_t length) {
    return loom_picture_read((LoomClipboardBuffer){data, length});
}
void loom_input_observe(void (*_Nonnull received)(void));
int64_t loom_idle_last_input(void);
uint64_t loom_idle_ticks(void);
void loom_keyboard_observe(void (*_Nonnull changed)(void));
void loom_keyboard_layouts(void (*_Nonnull found)(uint64_t handle, const char *_Nonnull language, bool active));
void loom_displays_reset(void);
void loom_displays_place(int32_t left, int32_t top, float scale, LoomWindowPlace frame, LoomWindowPlace work);
void loom_displays_observe(void (*_Nonnull changed)(void));
void loom_displays_list(void (*_Nonnull display)(const char *_Nonnull path, LoomDisplay display));
bool loom_dialog_show(uint32_t id, bool save, uint64_t owner, uint32_t options, const char *_Nonnull title, const char *_Nonnull button,
                      const char *_Nonnull folder, const char *_Nonnull name, const char *_Nonnull extension, const char *_Nonnull filters,
                      void (*_Nonnull event)(uint32_t id, uint32_t kind, const char *_Nonnull text));
void loom_dialog_cancel(uint32_t id);
bool loom_share_show(uint32_t id, uint64_t window, const char *_Nonnull title, const char *_Nonnull text, const char *_Nonnull link, const char *_Nonnull files,
                     void (*_Nonnull reply)(uint32_t id, bool shared));
void loom_transport_observe(void (*_Nonnull event)(uint32_t kind, int64_t value));
bool loom_transport_show(LoomTransport state, uint32_t changes, const char *_Nonnull title, const char *_Nonnull artist, LoomClipboardBytes artwork);
static inline bool loom_show_transport(LoomTransport state, uint32_t changes, const char *_Nonnull title, const char *_Nonnull artist, const uint8_t *_Nonnull artwork, size_t length) {
    return loom_transport_show(state, changes, title, artist, (LoomClipboardBytes){artwork, length});
}
void loom_transport_clear(void);
LoomNetwork loom_network_state(void);
void loom_network_observe(void (*_Nonnull changed)(void));
void loom_power_observe(void (*_Nonnull changed)(void));
void loom_power_stop(void);
bool loom_memory_low(void);
void loom_memory_observe(void (*_Nonnull low)(void));
void loom_memory_stop(void);
int32_t loom_capability_access(const char *_Nonnull name);
void loom_capability_request(uint32_t id, const char *_Nonnull name, void (*_Nonnull reply)(uint32_t id, int32_t status));
void loom_location_access(uint32_t id, void (*_Nonnull reply)(uint32_t id, int32_t status));
void loom_location_find(uint32_t id, uint32_t meters, int64_t age, int64_t timeout, void (*_Nonnull reply)(uint32_t id, LoomPlace place));
void loom_location_cancel(uint32_t id);
int64_t loom_process_start(uint32_t process);
void loom_process_name(uint32_t process, void (*_Nonnull found)(const char *_Nonnull name));
void loom_process_app(uint32_t process, void (*_Nonnull found)(const char *_Nonnull app));
uint32_t loom_process_windows(uint32_t process);
uint32_t loom_process_visible_windows(void);
LoomProcessWindow loom_process_window(uint32_t index);
void loom_process_window_class(uint32_t index, void (*_Nonnull found)(const char *_Nonnull name));
LoomProcessWindow loom_process_find_window(uint64_t window);
LoomProcessWindow loom_process_foreground(void);
void loom_process_frame_title(uint64_t window, void (*_Nonnull found)(const char *_Nonnull title));
void loom_process_window_title(uint64_t window, void (*_Nonnull found)(const char *_Nonnull title));
void loom_process_window_app(uint64_t window, void (*_Nonnull found)(const char *_Nonnull app));
bool loom_process_restore(uint64_t window);
bool loom_process_focus(uint64_t window);
bool loom_shield_window(uint64_t window, uint32_t affinity);
int64_t loom_protection_run(bool opens, LoomClipboardBytes data, LoomClipboardBytes entropy);
bool loom_protection_take(LoomClipboardBuffer bytes);
LoomAppearance loom_appearance_state(void);
void loom_appearance_observe(void (*_Nonnull changed)(void));
void loom_time_zone(void (*_Nonnull found)(const char *_Nonnull name));
bool loom_assistive_announce(uint64_t window, const char *_Nonnull text);
bool loom_file_preview_observe(void (*_Nonnull changed)(bool visible));
void loom_file_preview_stop(void);
bool loom_file_preview_show(uint32_t id, uint64_t owner, const char *_Nonnull path, const char *_Nonnull title,
                            void (*_Nonnull reply)(uint32_t id, bool shown));
void loom_file_preview_hide(void);
void loom_sound_beep(void);
typedef struct { const int16_t *_Nonnull data; size_t length; } LoomSpeechSamples;
void loom_speech_engines(void (*_Nonnull attribute)(const char *_Nonnull engine, const char *_Nonnull name, const char *_Nonnull value));
void loom_speech_locale(uint32_t language, void (*_Nonnull found)(const char *_Nonnull name));
bool loom_speech_open(uint32_t id, const char *_Nonnull engine, uint32_t rate,
                      void (*_Nonnull event)(uint32_t id, int32_t kind, int32_t status, const char *_Nonnull words));
void loom_speech_write(uint32_t id, LoomSpeechSamples samples);
void loom_speech_finish(uint32_t id);
void loom_speech_close(uint32_t id);
static inline void loom_speech_samples(uint32_t id, const int16_t *_Nonnull data, size_t length) {
    if (length > 0) { loom_speech_write(id, (LoomSpeechSamples){data, length}); }
}
typedef struct { uint32_t rate, end; } LoomMicrophone;
typedef struct { uint32_t count, end; bool moved; } LoomRecorded;
typedef struct { int16_t *_Nonnull data; size_t length; } LoomMicrophoneSamples;
LoomMicrophone loom_microphone_open(uint32_t id, const char *_Nonnull endpoint, void (*_Nonnull ready)(uint32_t id));
LoomRecorded loom_microphone_read(uint32_t id, LoomMicrophoneSamples samples);
void loom_microphone_close(uint32_t id);
static inline LoomRecorded loom_microphone_copy(uint32_t id, int16_t *_Nonnull data, size_t length) {
    return loom_microphone_read(id, (LoomMicrophoneSamples){data, length});
}
typedef struct { uint8_t *_Nonnull data; size_t length; } LoomSpellingText;
typedef struct { bool *_Nonnull data; size_t length; } LoomSpellingMarks;
size_t loom_spelling_languages(bool preferred_ones, LoomSpellingText text);
bool loom_spelling_check(const char *_Nonnull languages, const char *_Nonnull words, LoomSpellingMarks wrong);
size_t loom_spelling_guess(const char *_Nonnull language, const char *_Nonnull word, size_t limit, LoomSpellingText text);
bool loom_spelling_learn(const char *_Nonnull language, const char *_Nonnull word);
static inline size_t loom_spelling_languages_read(bool preferred_ones, uint8_t *_Nonnull data, size_t length) {
    return loom_spelling_languages(preferred_ones, (LoomSpellingText){data, length});
}
static inline bool loom_spelling_check_words(const char *_Nonnull languages, const char *_Nonnull words, bool *_Nonnull wrong, size_t count) {
    return loom_spelling_check(languages, words, (LoomSpellingMarks){wrong, count});
}
static inline size_t loom_spelling_guess_read(const char *_Nonnull language, const char *_Nonnull word, size_t limit, uint8_t *_Nonnull data, size_t length) {
    return loom_spelling_guess(language, word, limit, (LoomSpellingText){data, length});
}
typedef struct { int32_t x, y, width, height; } LoomWebArea;
uint64_t loom_window_handle(uint32_t id);
bool loom_web_available(void);
void loom_web_observe(bool (*_Nonnull allows)(uint32_t id, uint64_t navigation, int32_t kind, uint32_t flags, const char *_Nonnull url),
                      void (*_Nonnull receive)(uint32_t id, uint32_t kind, uint64_t number, int32_t value, const char *_Nonnull first, const char *_Nonnull second));
bool loom_web_open(uint32_t id, const char *_Nonnull folder, const char *_Nonnull profile, const char *_Nonnull schemes, bool is_private, bool inspectable, bool transparent);
void loom_web_add_script(uint32_t id, const char *_Nonnull source);
void loom_web_navigate(uint32_t id, const char *_Nonnull url);
void loom_web_reload(uint32_t id);
void loom_web_stop(uint32_t id);
void loom_web_call(uint32_t id, uint64_t ticket, const char *_Nonnull method, const char *_Nonnull parameters);
void loom_web_set_background(uint32_t id, uint8_t red, uint8_t green, uint8_t blue);
void loom_web_place(uint32_t id, uint64_t window, LoomWebArea area, LoomWebArea clip);
void loom_web_hide(uint32_t id);
void loom_web_focus(uint32_t id, int32_t step);
void loom_web_unfocus(uint32_t id);
void loom_web_answer(uint32_t id, uint64_t ticket, int32_t answer);
void loom_web_respond(uint32_t id, uint64_t ticket, int32_t status, const char *_Nonnull headers, LoomClipboardBytes body);
static inline void loom_web_respond_bytes(uint32_t id, uint64_t ticket, int32_t status, const char *_Nonnull headers, const uint8_t *_Nonnull data, size_t length) {
    loom_web_respond(id, ticket, status, headers, (LoomClipboardBytes){data, length});
}
void loom_web_close(uint32_t id);
void loom_web_clear_cache(const char *_Nonnull folder);
typedef struct { float x, y, width, height; } LoomTextPlace;
typedef struct { double angle; bool read; } LoomTextPage;
void loom_text_languages(void (*_Nonnull found)(const char *_Nonnull language));
uint32_t loom_text_side(void);
LoomTextPage loom_text_read(uint32_t id, const char *_Nonnull language, LoomClipboardBytes gray, uint32_t width, uint32_t height,
                            void (*_Nonnull word)(uint32_t id, uint32_t line, LoomTextPlace place, const char *_Nonnull text));
static inline LoomTextPage loom_text_pixels(uint32_t id, const char *_Nonnull language, const uint8_t *_Nonnull data, size_t length, uint32_t width, uint32_t height,
                                            void (*_Nonnull word)(uint32_t id, uint32_t line, LoomTextPlace place, const char *_Nonnull text)) {
    return loom_text_read(id, language, (LoomClipboardBytes){data, length}, width, height, word);
}
bool loom_hello_state(uint32_t id, void (*_Nonnull reply)(uint32_t id, int32_t availability, uint32_t present, uint32_t enrolled));
bool loom_hello_verify(uint32_t id, uint64_t window, const char *_Nonnull message, void (*_Nonnull reply)(uint32_t id, int32_t result));
void loom_hello_cancel(uint32_t id);
typedef struct { const int32_t *_Nonnull data; size_t length; } LoomPasskeyAlgorithms;
typedef struct { uint32_t user_verification, attestation, timeout; bool resident_key; } LoomPasskeyOptions;
typedef void (*LoomPasskeyReply)(uint32_t id, int32_t status, size_t credential, size_t attestation);
bool loom_passkey_supported(void);
bool loom_passkey_create(uint32_t id, uint64_t window, const char *_Nonnull relying_party, LoomClipboardBytes user, const char *_Nonnull user_name, const char *_Nonnull client_data,
                         const char *_Nonnull hash_algorithm, LoomPasskeyAlgorithms algorithms, LoomPasskeyOptions options, LoomPasskeyReply _Nonnull reply);
bool loom_passkey_take(uint32_t id, LoomClipboardBuffer bytes);
void loom_passkey_stop(uint32_t id);
static inline bool loom_passkey_make(uint32_t id, uint64_t window, const char *_Nonnull relying_party, const uint8_t *_Nonnull user, size_t user_length, const char *_Nonnull user_name,
                                     const char *_Nonnull client_data, const char *_Nonnull hash_algorithm, const int32_t *_Nonnull algorithms, size_t algorithm_count,
                                     LoomPasskeyOptions options, LoomPasskeyReply _Nonnull reply) {
    return user_length > 0 && algorithm_count > 0
        && loom_passkey_create(id, window, relying_party, (LoomClipboardBytes){user, user_length}, user_name, client_data, hash_algorithm,
                               (LoomPasskeyAlgorithms){algorithms, algorithm_count}, options, reply);
}
static inline bool loom_passkey_copy(uint32_t id, uint8_t *_Nonnull data, size_t length) {
    return length > 0 && loom_passkey_take(id, (LoomClipboardBuffer){data, length});
}
typedef struct { uint32_t width, height, rate, rate_base, bit_rate, key_interval; bool hevc; } LoomVideoFormat;
bool loom_video_start(uint32_t id, const char *_Nonnull path, LoomVideoFormat format, void (*_Nonnull wanted)(uint32_t id), void (*_Nonnull finished)(uint32_t id, bool done));
void loom_video_frame(uint32_t id, LoomVideoPixels rgba, int64_t time, int64_t duration);
void loom_video_end(uint32_t id);
void loom_video_cancel(uint32_t id);
typedef struct { uint32_t width, height; int64_t duration; } LoomVideoInfo;
typedef struct { float left, top, width, height; uint32_t turns; bool mirrored; uint32_t out_width, out_height; } LoomVideoView;
typedef struct { int64_t start, end, max_bytes; } LoomVideoRange;
typedef struct { uint8_t *_Nonnull ptr; size_t len; } LoomVideoPicture;
LoomVideoInfo loom_video_info(const char *_Nonnull path);
bool loom_video_still(const char *_Nonnull path, int64_t time, LoomVideoView view, LoomVideoPicture rgba);
bool loom_video_cut(uint32_t id, const char *_Nonnull source, const char *_Nonnull output, LoomVideoView view, LoomVideoRange range, void (*_Nonnull finished)(uint32_t id, bool done));
double loom_video_cut_progress(uint32_t id);
void loom_video_cut_stop(uint32_t id);
static inline bool loom_video_still_pixels(const char *_Nonnull path, int64_t time, LoomVideoView view, uint8_t *_Nonnull data, size_t length) {
    return length > 0 && loom_video_still(path, time, view, (LoomVideoPicture){data, length});
}
bool loom_movie_start(uint32_t id, const char *_Nonnull path, LoomMovieFormat format, void (*_Nonnull finished)(uint32_t id, bool done));
uint32_t loom_movie_frame(uint32_t id, LoomVideoPixels planes, int64_t time);
uint32_t loom_movie_sound(uint32_t id, LoomVideoPixels samples);
void loom_movie_finish(uint32_t id, int64_t end);
void loom_movie_cancel(uint32_t id);
bool loom_movie_join(uint32_t id, const char *_Nonnull paths, const char *_Nonnull output, int64_t start, int64_t end, void (*_Nonnull finished)(uint32_t id, int64_t length));
void loom_movie_join_stop(uint32_t id);
static inline uint32_t loom_movie_add_frame(uint32_t id, const uint8_t *_Nonnull data, size_t length, int64_t time) {
    return length > 0 ? loom_movie_frame(id, (LoomVideoPixels){data, length}, time) : 2;
}
static inline uint32_t loom_movie_add_sound(uint32_t id, const uint8_t *_Nonnull data, size_t length) {
    return length > 0 ? loom_movie_sound(id, (LoomVideoPixels){data, length}) : 2;
}
bool loom_film_open(uint32_t id, const char *_Nonnull path, void (*_Nonnull picture)(uint32_t id, uint32_t width, uint32_t height), void (*_Nonnull event)(uint32_t id, uint32_t kind, int64_t value));
void loom_film_play(uint32_t id);
void loom_film_pause(uint32_t id);
void loom_film_seek(uint32_t id, int64_t time);
void loom_film_volume(uint32_t id, float volume);
int64_t loom_film_time(uint32_t id);
bool loom_film_read(uint32_t id, LoomMaskBuffer planes);
void loom_film_close(uint32_t id);
static inline bool loom_film_copy(uint32_t id, uint8_t *_Nonnull planes, size_t length) {
    return length > 0 && loom_film_read(id, (LoomMaskBuffer){planes, length});
}
static inline void loom_video_pixels(uint32_t id, const uint8_t *_Nonnull data, size_t length, int64_t time, int64_t duration) {
    if (length > 0) { loom_video_frame(id, (LoomVideoPixels){data, length}, time, duration); }
}
bool loom_toasts_connect(const char *_Nonnull app, const char *_Nonnull name, const char *_Nonnull input, void (*_Nonnull activated)(const char *_Nonnull arguments, const char *_Nonnull typed));
uint32_t loom_toasts_setting(void);
bool loom_toasts_unrestricted(void);
bool loom_toasts_show(const char *_Nonnull xml, const char *_Nonnull tag, const char *_Nonnull group);
bool loom_toasts_list(const char *_Nonnull group, void (*_Nonnull shown)(const char *_Nonnull tag));
void loom_toasts_remove(const char *_Nonnull tag, const char *_Nonnull group);
void loom_toasts_clear(void);
size_t loom_clipboard_size(uint32_t format);
bool loom_clipboard_read(uint32_t format, LoomClipboardBuffer bytes);
bool loom_clipboard_write(uint32_t format, LoomClipboardBytes bytes);
static inline bool loom_read_bytes(uint32_t format, uint8_t *_Nonnull data, size_t length) {
    return loom_clipboard_read(format, (LoomClipboardBuffer){data, length});
}
static inline int64_t loom_protect_bytes(bool opens, const uint8_t *_Nonnull data, size_t length, const uint8_t *_Nonnull entropy, size_t entropy_length) {
    return loom_protection_run(opens, (LoomClipboardBytes){data, length}, (LoomClipboardBytes){entropy, entropy_length});
}
static inline bool loom_take_protected(uint8_t *_Nonnull data, size_t length) {
    return loom_protection_take((LoomClipboardBuffer){data, length});
}
static inline bool loom_write_bytes(uint32_t format, const uint8_t *_Nonnull data, size_t length) {
    return loom_clipboard_write(format, (LoomClipboardBytes){data, length});
}
#endif
#if defined(__linux__) && !defined(__ANDROID__)
bool loom_webkit_start(const char *_Nonnull path, void (*_Nonnull event)(uint32_t kind, uint32_t page, const char *_Nonnull text));
bool loom_webkit_send(const char *_Nonnull command);
void loom_webkit_open(uint32_t page);
void loom_webkit_close(uint32_t page);
bool loom_webkit_show(uint32_t page, uint32_t image);
void loom_webkit_hold(uint32_t page, bool held);
void loom_webkit_focus(uint32_t page, void (*_Nullable typed)(uint32_t page, uint32_t flags, const char *_Nonnull name, const char *_Nonnull text));
typedef struct { double value; bool known; } LoomReading;
typedef struct {
    double latitude, longitude, accuracy;
    LoomReading altitude, speed, heading;
    uint64_t seconds, microseconds;
    bool dated;
} LoomLocation;
typedef struct {
    double red, green, blue;
    uint32_t color_scheme;
    bool has_accent, reduced_motion, high_contrast;
} LoomPortalAppearance;
bool loom_portal_connect(void (*_Nonnull event)(uint32_t kind, uint32_t id, uint32_t code, const char *_Nonnull text),
                         void (*_Nonnull located)(const char *_Nonnull session, LoomLocation place));
void loom_portal_text(const char *_Nonnull name, const char *_Nonnull text);
void loom_portal_flag(const char *_Nonnull name, bool on);
void loom_portal_path(const char *_Nonnull name, const char *_Nonnull path);
void loom_portal_filter(const char *_Nonnull name);
void loom_portal_rule(uint32_t kind, const char *_Nonnull pattern);
void loom_portal_send(uint32_t id, const char *_Nonnull member, const char *_Nonnull parent, const char *_Nonnull title);
void loom_portal_create_session(uint32_t id, const char *_Nonnull token, uint32_t accuracy);
void loom_portal_start_session(uint32_t id, const char *_Nonnull session, const char *_Nonnull token);
void loom_portal_inhibit(uint32_t id, const char *_Nonnull token, const char *_Nonnull reason);
void loom_portal_access_camera(uint32_t id, const char *_Nonnull token);
void loom_portal_appearance(uint32_t id, void (*_Nonnull appeared)(uint32_t id, bool found, LoomPortalAppearance appearance));
void loom_portal_network(uint32_t id, void (*_Nonnull status)(uint32_t id, bool known, bool available, bool metered, uint32_t connectivity));
void loom_portal_screencast(uint32_t id, void (*_Nonnull types)(uint32_t id, bool known, uint32_t types));
bool loom_portal_network_observe(void (*_Nonnull changed)(void));
void loom_portal_proxies(uint32_t id, const char *_Nonnull uri);
void loom_portal_create_shortcuts(uint32_t id, const char *_Nonnull token, const char *_Nonnull session);
void loom_portal_bind_shortcut(uint32_t id, const char *_Nonnull session, const char *_Nonnull shortcut, const char *_Nonnull description,
                               const char *_Nonnull trigger, const char *_Nonnull parent, const char *_Nonnull token);
void loom_portal_close(const char *_Nonnull handle);
void loom_portal_close_session(const char *_Nonnull session);
bool loom_portal_open_uri(const char *_Nonnull uri);
bool loom_portal_open_file(const char *_Nonnull path, bool reveal);
bool loom_portal_show_items(const char *_Nonnull uris);
bool loom_notifications_connect(void (*_Nonnull event)(uint32_t kind, uint32_t id, uint32_t code, const char *_Nonnull text));
bool loom_notifications_capabilities(uint32_t id);
bool loom_notifications_inhibited(uint32_t id);
void loom_notifications_action(const char *_Nonnull name, const char *_Nonnull title);
void loom_notifications_text(const char *_Nonnull name, const char *_Nonnull text);
void loom_notifications_flag(const char *_Nonnull name, bool on);
bool loom_notifications_send(uint32_t id, uint32_t replaces, const char *_Nonnull summary, const char *_Nonnull body);
void loom_notifications_close(uint32_t id);
bool loom_fprint_connect(void (*_Nonnull event)(uint32_t kind, uint32_t id, uint32_t code, const char *_Nonnull text));
bool loom_fprint_call(uint32_t id, const char *_Nonnull member, const char *_Nonnull device);
typedef struct { const uint8_t *_Nonnull data; size_t length; } LoomSearchBytes;
void loom_search_connect(const char *_Nonnull name, const char *_Nonnull path, uint64_t token,
                         void (*_Nonnull call)(uint64_t token, uint32_t kind, LoomSearchBytes ids, LoomSearchBytes terms));
void loom_search_disconnect(void);
void loom_search_result(const char *_Nonnull id);
void loom_search_meta(const char *_Nonnull id, const char *_Nonnull name, const char *_Nonnull description);
void loom_search_icon(int32_t width, int32_t height, int32_t stride, bool alpha, int32_t bits, int32_t channels, LoomSearchBytes pixels);
static inline void loom_search_pixels(int32_t width, int32_t height, int32_t stride, bool alpha, int32_t bits, int32_t channels, const uint8_t *_Nonnull pixels, size_t length) {
    loom_search_icon(width, height, stride, alpha, bits, channels, (LoomSearchBytes){pixels, length});
}
bool loom_player_connect(int64_t (*_Nonnull position)(void), void (*_Nonnull event)(uint32_t kind, int64_t value, const char *_Nonnull track));
void loom_player_artist(const char *_Nonnull name);
void loom_player_artwork(const char *_Nonnull uri);
void loom_player_publish(const char *_Nonnull status, double rate, const char *_Nonnull track, int64_t length, const char *_Nonnull title, bool next, bool previous, bool seek);
bool loom_player_register(void);
void loom_player_seeked(int64_t position);
void loom_player_withdraw(void);
bool loom_tray_connect(void (*_Nonnull event)(uint32_t kind, int32_t id));
void loom_tray_separator(int32_t id, int32_t parent);
void loom_tray_command(int32_t id, int32_t parent, const char *_Nonnull label, bool checked, bool enabled);
void loom_tray_publish(const char *_Nonnull id, const char *_Nonnull title, const char *_Nonnull icon, const char *_Nonnull tooltip);
bool loom_tray_register(void);
void loom_tray_withdraw(void);
bool loom_launcher_connect(void (*_Nonnull restarted)(void));
bool loom_launcher_update(const char *_Nonnull uri, int64_t count);
typedef struct { uint32_t width, height, uri, modified; } LoomFilePicture;
typedef struct { uint8_t *_Nonnull data; size_t length; } LoomFileBuffer;
LoomFilePicture loom_file_picture(const char *_Nonnull path, uint32_t pixels);
bool loom_file_picture_read(LoomFileBuffer buffer);
static inline bool loom_file_picture_copy(uint8_t *_Nonnull data, size_t length) {
    return length > 0 && loom_file_picture_read((LoomFileBuffer){data, length});
}
void loom_file_icon_theme(void (*_Nonnull found)(const char *_Nonnull name));
bool loom_thumbnails_connect(void (*_Nonnull finished)(uint32_t id));
bool loom_thumbnails_queue(uint32_t id, const char *_Nonnull uri, const char *_Nonnull type, const char *_Nonnull flavor);
void loom_thumbnails_cancel(uint32_t id);
bool loom_previewer_connect(void (*_Nonnull changed)(bool visible));
bool loom_previewer_show(const char *_Nonnull uri);
void loom_previewer_hide(void);
typedef struct { double x, y, width, height; } LoomArea;
typedef struct {
    LoomArea bounds, work;
    double scale, refresh;
    bool primary;
} LoomMonitor;
bool loom_monitors_observe(void (*_Nonnull changed)(void));
LoomArea loom_monitors_front(void);
void loom_monitors_list(void (*_Nonnull monitor)(const char *_Nonnull name, LoomMonitor monitor));
void loom_input_observe(void (*_Nonnull received)(void));
int64_t loom_idle_mutter(void);
int64_t loom_idle_screen_saver(void);
void loom_power_observe(uint64_t id, void (*_Nonnull changed)(uint64_t id, bool known, bool present, double percentage));
void loom_power_stop(void);
void loom_session_observe(void (*_Nonnull event)(uint32_t kind, uint64_t id, int32_t first, int32_t second));
bool loom_session_read(uint64_t id, uint32_t service);
bool loom_session_delay_sleep(uint64_t id);
void loom_session_allow_sleep(uint64_t id);
bool loom_programs_connect(void);
int32_t loom_programs_frontmost(void);
uint32_t loom_programs_window(int32_t process);
void loom_programs_activate(uint32_t window);
bool loom_keyboard_observe(void (*_Nonnull changed)(void));
void loom_keyboard_layouts(void (*_Nonnull found)(const char *_Nonnull layouts, const char *_Nonnull variants, int32_t selected));
typedef struct { const uint8_t *_Nonnull data; size_t length; } LoomSecretBytes;
typedef struct { uint8_t *_Nonnull data; size_t length; } LoomSecretBuffer;
void loom_secrets_argument(LoomSecretBytes bytes);
bool loom_secrets_call(uint32_t operation);
size_t loom_secrets_count(void);
size_t loom_secrets_size(size_t index);
bool loom_secrets_read(size_t index, LoomSecretBuffer bytes);
void loom_secrets_finish(void);
static inline void loom_secrets_give(const uint8_t *_Nonnull data, size_t length) {
    loom_secrets_argument((LoomSecretBytes){data, length});
}
static inline bool loom_secrets_take(size_t index, uint8_t *_Nonnull data, size_t length) {
    return loom_secrets_read(index, (LoomSecretBuffer){data, length});
}
typedef struct { const uint8_t *_Nonnull data; size_t length; } LoomPasteboardBytes;
typedef struct { uint8_t *_Nonnull data; size_t length; } LoomPasteboardBuffer;
bool loom_pasteboard_connect(void (*_Nonnull changed)(const char *_Nonnull formats));
void loom_pasteboard_formats(void (*_Nonnull found)(const char *_Nonnull formats));
void loom_pasteboard_add(const char *_Nonnull format, LoomPasteboardBytes bytes);
bool loom_pasteboard_offer(void);
int64_t loom_pasteboard_read(const char *_Nonnull format, size_t limit);
int64_t loom_pasteboard_png(uint32_t width, uint32_t height, LoomPasteboardBytes bytes);
bool loom_pasteboard_result(LoomPasteboardBuffer bytes);
static inline void loom_pasteboard_give(const char *_Nonnull format, const uint8_t *_Nonnull data, size_t length) {
    loom_pasteboard_add(format, (LoomPasteboardBytes){data, length});
}
static inline int64_t loom_pasteboard_encode(uint32_t width, uint32_t height, const uint8_t *_Nonnull data, size_t length) {
    return loom_pasteboard_png(width, height, (LoomPasteboardBytes){data, length});
}
static inline bool loom_pasteboard_take(uint8_t *_Nonnull data, size_t length) {
    return loom_pasteboard_result((LoomPasteboardBuffer){data, length});
}
#endif
bool loom_host_drag_file(const char *_Nonnull path);
bool loom_host_drag_picture(uint32_t image, float x, float y, float w, float h);
void loom_host_on_drop(void (*_Nonnull path)(const char *_Nonnull path), void (*_Nonnull change)(uint32_t kind, float x, float y));
void loom_host_on_drop_content(void (*_Nonnull carry)(bool has_text, const char *_Nonnull text, bool has_picture, const char *_Nonnull type, size_t count));
bool loom_host_drop_picture_read(LoomMaskBuffer bytes);
static inline bool loom_host_drop_picture(uint8_t *_Nonnull data, size_t length) {
    return length > 0 && loom_host_drop_picture_read((LoomMaskBuffer){data, length});
}
void loom_host_on_key_up(void (*_Nonnull released)(const char *_Nonnull name));
void loom_host_on_pinch(void (*_Nonnull change)(uint32_t kind, float x, float y, float magnification));
void loom_host_on_turn(void (*_Nonnull change)(uint32_t kind, float x, float y, float degrees));
void loom_host_on_finger(bool (*_Nonnull change)(uint32_t kind, float x, float y));
void loom_host_on_glide(bool (*_Nonnull step)(float x, float y, float dx, float dy));
void loom_host_on_lift(bool (*_Nonnull lift)(void));
uint32_t loom_host_scroll_modifiers(void);
void loom_host_on_scroll_start(void (*_Nonnull start)(void));
void loom_host_on_scroll_cancel(void (*_Nonnull cancel)(void));
void loom_host_on_paste(void (*_Nonnull paste)(void));
void loom_host_paste(void);
void loom_host_copy(const char *_Nonnull text);
void loom_host_select(const char *_Nonnull text);
void loom_host_paste_selection(void);
void loom_host_open_url(const char *_Nonnull url);
void loom_host_quit(void);
bool loom_host_lifecycle(void);

#endif
