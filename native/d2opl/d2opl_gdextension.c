/* Copyright (C) 2026 the Sidescroller Recomps contributors.
 * Licensed under the GNU General Public License v2 or later. See LICENSE.md.
 *
 * Makes the sound chip emulation in opl2.c available to Godot as a class:
 *
 *     var chip: Object = ClassDB.instantiate("D2Opl")
 *     chip.write(0x20, 0x01)       # set a register
 *     var s: int = chip.sample()   # the next sample, -32768..32767, at 49716 Hz
 *     chip.reset()
 *     chip.free()                  # it is a plain Object, not reference counted
 *
 * Written against Godot's C interface for extensions, with no other library.
 * The header gdextension_interface.h is not kept in this repository; the
 * build script asks the user's own Godot to write it out
 * (tools/build_native.py).
 */
#include "gdextension_interface.h"
#include "blit.h"
#include "opl2.h"

#include <stddef.h>

#if defined(_WIN32)
#define D2_EXPORT __declspec(dllexport)
#else
#define D2_EXPORT __attribute__((visibility("default")))
#endif

/* Godot's StringName and String are each one pointer wide. */
typedef struct {
	void *opaque;
} D2StringName;
typedef struct {
	void *opaque;
} D2String;

#define PROPERTY_USAGE_DEFAULT 6

static GDExtensionClassLibraryPtr library;
static GDExtensionInterfaceStringNameNewWithLatin1Chars string_name_new;
static GDExtensionInterfaceStringNewWithLatin1Chars string_new;
static GDExtensionInterfaceClassdbRegisterExtensionClass6 register_class;
static GDExtensionInterfaceClassdbRegisterExtensionClassMethod register_method;
static GDExtensionInterfaceClassdbConstructObject3 construct_object;
static GDExtensionInterfaceObjectSetInstance object_set_instance;
static GDExtensionInterfaceMemAlloc mem_alloc;
static GDExtensionInterfaceMemFree mem_free;
static GDExtensionVariantFromTypeConstructorFunc variant_from_int;
static GDExtensionTypeFromVariantConstructorFunc int_from_variant;
static GDExtensionTypeFromVariantConstructorFunc pba_from_variant;
static GDExtensionVariantFromTypeConstructorFunc variant_from_pba;
static GDExtensionInterfacePackedByteArrayOperatorIndex pba_index;
static GDExtensionInterfacePackedByteArrayOperatorIndexConst pba_index_const;
static GDExtensionPtrBuiltInMethod pba_size;
static GDExtensionPtrBuiltInMethod pba_resize;
static GDExtensionPtrConstructor pba_new;
static GDExtensionPtrDestructor pba_free;
static GDExtensionVariantFromTypeConstructorFunc variant_from_stereo;
static GDExtensionInterfacePackedVector2ArrayOperatorIndex stereo_index;
static GDExtensionPtrBuiltInMethod stereo_resize;
static GDExtensionPtrConstructor stereo_new;
static GDExtensionPtrDestructor stereo_free;

static D2StringName name_class;
static D2StringName name_parent;
static D2StringName name_empty;
static D2StringName name_blit;
static D2String string_empty;

/* --- the class -------------------------------------------------------- */

static GDExtensionObjectPtr create_instance(void *class_userdata, GDExtensionBool notify_postinitialize) {
	(void)class_userdata;
	(void)notify_postinitialize;
	GDExtensionObjectPtr object = construct_object(&name_parent);
	Opl2Chip *chip = (Opl2Chip *)mem_alloc(sizeof(Opl2Chip));
	opl2_reset(chip);
	object_set_instance(object, &name_class, chip);
	return object;
}

static void free_instance(void *class_userdata, GDExtensionClassInstancePtr instance) {
	(void)class_userdata;
	if (instance != NULL) {
		mem_free(instance);
	}
}

/* --- write(reg, value) ------------------------------------------------ */

static void write_ptrcall(void *userdata, GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr *args,
		GDExtensionTypePtr ret) {
	(void)userdata;
	(void)ret;
	opl2_write((Opl2Chip *)instance, (uint8_t)(*(const int64_t *)args[0]), (uint8_t)(*(const int64_t *)args[1]));
}

static void write_call(void *userdata, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr *args,
		GDExtensionInt argument_count, GDExtensionVariantPtr ret, GDExtensionCallError *error) {
	(void)userdata;
	(void)ret;
	if (argument_count < 2) {
		error->error = GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS;
		error->expected = 2;
		return;
	}
	int64_t reg = 0;
	int64_t value = 0;
	int_from_variant(&reg, (GDExtensionVariantPtr)args[0]);
	int_from_variant(&value, (GDExtensionVariantPtr)args[1]);
	opl2_write((Opl2Chip *)instance, (uint8_t)reg, (uint8_t)value);
	error->error = GDEXTENSION_CALL_OK;
}

/* --- sample() ---------------------------------------------------------- */

static void sample_ptrcall(void *userdata, GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr *args,
		GDExtensionTypePtr ret) {
	(void)userdata;
	(void)args;
	*(int64_t *)ret = opl2_sample((Opl2Chip *)instance);
}

static void sample_call(void *userdata, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr *args,
		GDExtensionInt argument_count, GDExtensionVariantPtr ret, GDExtensionCallError *error) {
	(void)userdata;
	(void)args;
	(void)argument_count;
	int64_t value = opl2_sample((Opl2Chip *)instance);
	variant_from_int(ret, &value);
	error->error = GDEXTENSION_CALL_OK;
}

/* --- reset() ----------------------------------------------------------- */

static void reset_ptrcall(void *userdata, GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr *args,
		GDExtensionTypePtr ret) {
	(void)userdata;
	(void)args;
	(void)ret;
	opl2_reset((Opl2Chip *)instance);
}

static void reset_call(void *userdata, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr *args,
		GDExtensionInt argument_count, GDExtensionVariantPtr ret, GDExtensionCallError *error) {
	(void)userdata;
	(void)args;
	(void)argument_count;
	(void)ret;
	opl2_reset((Opl2Chip *)instance);
	error->error = GDEXTENSION_CALL_OK;
}

/* --- D2Blit: planes(src, src_off, pitch, rows) -------------------------- */

static GDExtensionObjectPtr blit_create_instance(void *class_userdata, GDExtensionBool notify_postinitialize) {
	(void)class_userdata;
	(void)notify_postinitialize;
	GDExtensionObjectPtr object = construct_object(&name_parent);
	/* No instance data: the method is stateless, but the object must be bound
	 * to the class or it would not have the method. */
	object_set_instance(object, &name_blit, NULL);
	return object;
}

static void blit_free_instance(void *class_userdata, GDExtensionClassInstancePtr instance) {
	(void)class_userdata;
	(void)instance;
}

/* The conversion behind planes(): fills `out` (an empty PackedByteArray) or leaves it empty when the
 * request is outside `src` or makes no sense (the caller then uses its own loop). */
static void planes_into(GDExtensionConstTypePtr src, int64_t src_off, int64_t pitch, int64_t rows, GDExtensionTypePtr out) {
	if (rows <= 0 || src_off < 0 || pitch < D2_BLIT_WIDTH) {
		return;
	}
	int64_t size = 0;
	pba_size((GDExtensionTypePtr)src, NULL, &size, 0);
	if (src_off + (rows - 1) * pitch + D2_BLIT_WIDTH > size) {
		return;
	}
	int64_t total = 4 * rows * D2_BLIT_ROW_BYTES;
	const GDExtensionConstTypePtr resize_args[1] = { &total };
	int64_t resized = 0;    /* resize() returns an Error: it needs somewhere to put it */
	pba_resize(out, resize_args, &resized, 1);
	d2_blit_planes(pba_index_const(src, 0), src_off, pitch, rows, pba_index(out, 0));
}

static void planes_ptrcall(void *userdata, GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr *args,
		GDExtensionTypePtr ret) {
	(void)userdata;
	(void)instance;
	planes_into(args[0], *(const int64_t *)args[1], *(const int64_t *)args[2], *(const int64_t *)args[3], ret);
}

/* A PackedByteArray is an opaque 16 bytes to an extension (Godot's extension_api.json, builtin_class_sizes):
 * the Variant version needs real storage for one, constructed and destroyed here. */
typedef struct {
	_Alignas(8) uint8_t opaque[16];
} D2Bytes;

static void planes_call(void *userdata, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr *args,
		GDExtensionInt argument_count, GDExtensionVariantPtr ret, GDExtensionCallError *error) {
	(void)userdata;
	(void)instance;
	if (argument_count < 4) {
		error->error = GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS;
		error->expected = 4;
		return;
	}
	D2Bytes src;
	D2Bytes out;
	pba_new(&out, NULL);
	pba_from_variant(&src, (GDExtensionVariantPtr)args[0]);
	int64_t src_off = 0;
	int64_t pitch = 0;
	int64_t rows = 0;
	int_from_variant(&src_off, (GDExtensionVariantPtr)args[1]);
	int_from_variant(&pitch, (GDExtensionVariantPtr)args[2]);
	int_from_variant(&rows, (GDExtensionVariantPtr)args[3]);
	planes_into(&src, src_off, pitch, rows, &out);
	variant_from_pba(ret, &out);
	pba_free(&src);
	pba_free(&out);
	error->error = GDEXTENSION_CALL_OK;
}

/* --- D2Blit: compose(p0, p1, p2, p3, display_start, stride, split, pan, compat, y0, y1) --- */

/* The conversion behind compose(): fills `out` (an empty PackedByteArray) or leaves it empty when a
 * plane is smaller than 64 KiB or the row range makes no sense (the caller then uses its own loop). */
static void compose_into(const GDExtensionConstTypePtr planes[4], int64_t display_start, int64_t stride,
		int64_t split, int64_t pan, int64_t compat, int64_t y0, int64_t y1, GDExtensionTypePtr out) {
	if (y0 < 0 || y1 > 200 || y1 <= y0) {
		return;
	}
	for (int p = 0; p < 4; p++) {
		int64_t size = 0;
		pba_size((GDExtensionTypePtr)planes[p], NULL, &size, 0);
		if (size < 65536) {
			return;
		}
	}
	int64_t total = (y1 - y0) * D2_BLIT_WIDTH;
	const GDExtensionConstTypePtr resize_args[1] = { &total };
	int64_t resized = 0;    /* resize() returns an Error: it needs somewhere to put it */
	pba_resize(out, resize_args, &resized, 1);
	d2_blit_compose(pba_index_const(planes[0], 0), pba_index_const(planes[1], 0),
			pba_index_const(planes[2], 0), pba_index_const(planes[3], 0),
			display_start, stride, split, pan, compat, y0, y1, pba_index(out, 0));
}

static void compose_ptrcall(void *userdata, GDExtensionClassInstancePtr instance,
		const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret) {
	(void)userdata;
	(void)instance;
	compose_into(args, *(const int64_t *)args[4], *(const int64_t *)args[5], *(const int64_t *)args[6],
			*(const int64_t *)args[7], *(const int64_t *)args[8], *(const int64_t *)args[9],
			*(const int64_t *)args[10], ret);
}

static void compose_call(void *userdata, GDExtensionClassInstancePtr instance,
		const GDExtensionConstVariantPtr *args, GDExtensionInt argument_count, GDExtensionVariantPtr ret,
		GDExtensionCallError *error) {
	(void)userdata;
	(void)instance;
	if (argument_count < 11) {
		error->error = GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS;
		error->expected = 11;
		return;
	}
	D2Bytes planes[4];
	const GDExtensionConstTypePtr plane_ptrs[4] = { &planes[0], &planes[1], &planes[2], &planes[3] };
	D2Bytes out;
	pba_new(&out, NULL);
	for (int p = 0; p < 4; p++) {
		pba_from_variant(&planes[p], (GDExtensionVariantPtr)args[p]);
	}
	int64_t display_start = 0;
	int64_t stride = 0;
	int64_t split = 0;
	int64_t pan = 0;
	int64_t compat = 0;
	int64_t y0 = 0;
	int64_t y1 = 0;
	int_from_variant(&display_start, (GDExtensionVariantPtr)args[4]);
	int_from_variant(&stride, (GDExtensionVariantPtr)args[5]);
	int_from_variant(&split, (GDExtensionVariantPtr)args[6]);
	int_from_variant(&pan, (GDExtensionVariantPtr)args[7]);
	int_from_variant(&compat, (GDExtensionVariantPtr)args[8]);
	int_from_variant(&y0, (GDExtensionVariantPtr)args[9]);
	int_from_variant(&y1, (GDExtensionVariantPtr)args[10]);
	compose_into(plane_ptrs, display_start, stride, split, pan, compat, y0, y1, &out);
	variant_from_pba(ret, &out);
	for (int p = 0; p < 4; p++) {
		pba_free(&planes[p]);
	}
	pba_free(&out);
	error->error = GDEXTENSION_CALL_OK;
}

/* Render an entire block of stereo frames in one call. Each command is a little-endian
 * 16-bit frame offset, register and value. Keep source order for simultaneous writes.
 * Standard Godot export templates use single-precision Vector2. */
static int32_t clip16(int32_t x) {
	return x > 32767 ? 32767 : x < -32768 ? -32768 : x;
}

static void audio_into(Opl2Chip *chip, GDExtensionConstTypePtr commands, int64_t frames,
		int64_t music, int64_t effects, GDExtensionTypePtr out) {
	if (frames < 1 || frames > 65536) return;
	int64_t bytes = 0;
	pba_size((GDExtensionTypePtr)commands, NULL, &bytes, 0);
	if (bytes % 4 != 0) return;
	const uint8_t *cmd = bytes ? pba_index_const(commands, 0) : NULL;
	const GDExtensionConstTypePtr resize_args[] = { &frames };
	int64_t err = 0;
	stereo_resize(out, resize_args, &err, 1);
	if (err) return;
	float *dst = stereo_index(out, 0);
	double m = music / (32768.0 * 1000000.0);
	double e = effects / (32768.0 * 1000000.0);
	for (int i = 0; i < frames; i++) {
		while (bytes >= 4 && (cmd[0] | (cmd[1] << 8)) <= i) {
			opl2_write(chip, cmd[2], cmd[3]);
			cmd += 4;
			bytes -= 4;
		}
		int32_t fx = 0;
		int32_t mix = opl2_mix(chip, &fx);
		float sample = (float)(music == effects ? clip16(mix) * m : clip16(mix - fx) * m + clip16(fx) * e);
		dst[2 * i] = dst[2 * i + 1] = sample;
	}
}

static void audio_ptrcall(void *userdata, GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr *args,
		GDExtensionTypePtr ret) {
	(void)userdata;
	audio_into(instance, args[0], *(const int64_t *)args[1], *(const int64_t *)args[2], *(const int64_t *)args[3], ret);
}

static void audio_call(void *userdata, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr *args,
		GDExtensionInt count, GDExtensionVariantPtr ret, GDExtensionCallError *error) {
	(void)userdata;
	if (count != 4) {
		error->error = count < 4 ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
		error->expected = 4;
		return;
	}
	D2Bytes src, out;
	int64_t params[3] = {0};
	stereo_new(&out, NULL);
	pba_from_variant(&src, (GDExtensionVariantPtr)args[0]);
	for (int i = 0; i < 3; i++) int_from_variant(&params[i], (GDExtensionVariantPtr)args[i + 1]);
	audio_into(instance, &src, params[0], params[1], params[2], &out);
	variant_from_stereo(ret, &out);
	pba_free(&src);
	stereo_free(&out);
	error->error = GDEXTENSION_CALL_OK;
}

/* --- registration ------------------------------------------------------ */

static GDExtensionPropertyInfo int_property(D2StringName *name) {
	GDExtensionPropertyInfo info;
	info.type = GDEXTENSION_VARIANT_TYPE_INT;
	info.name = name;
	info.class_name = &name_empty;
	info.hint = 0;
	info.hint_string = &string_empty;
	info.usage = PROPERTY_USAGE_DEFAULT;
	return info;
}

static void bind(const char *method, GDExtensionClassMethodCall call, GDExtensionClassMethodPtrCall ptrcall,
		int argument_count, const char *first, const char *second, int returns_int) {
	D2StringName name_method;
	D2StringName name_first;
	D2StringName name_second;
	string_name_new(&name_method, method, 1);
	string_name_new(&name_first, first, 1);
	string_name_new(&name_second, second, 1);

	GDExtensionPropertyInfo arguments[2];
	arguments[0] = int_property(&name_first);
	arguments[1] = int_property(&name_second);
	GDExtensionClassMethodArgumentMetadata metadata[2] = { GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE,
		GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE };
	GDExtensionPropertyInfo return_info = int_property(&name_empty);

	GDExtensionClassMethodInfo info;
	info.name = &name_method;
	info.method_userdata = NULL;
	info.call_func = call;
	info.ptrcall_func = ptrcall;
	info.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT;
	info.has_return_value = returns_int ? 1 : 0;
	info.return_value_info = returns_int ? &return_info : NULL;
	info.return_value_metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
	info.argument_count = (uint32_t)argument_count;
	info.arguments_info = arguments;
	info.arguments_metadata = metadata;
	info.default_argument_count = 0;
	info.default_arguments = NULL;
	register_method(library, &name_class, &info);
}

static GDExtensionPropertyInfo pba_property(D2StringName *name) {
	GDExtensionPropertyInfo info;
	info.type = GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY;
	info.name = name;
	info.class_name = &name_empty;
	info.hint = 0;
	info.hint_string = &string_empty;
	info.usage = PROPERTY_USAGE_DEFAULT;
	return info;
}

/* Shared signature for pixel conversion and audio blocks. */
static void bind_block(D2StringName *owner, const char *method, GDExtensionClassMethodCall call, GDExtensionClassMethodPtrCall ptrcall,
		const char *a0, const char *a1, const char *a2, const char *a3) {
	D2StringName name_method;
	D2StringName name_a0;
	D2StringName name_a1;
	D2StringName name_a2;
	D2StringName name_a3;
	string_name_new(&name_method, method, 1);
	string_name_new(&name_a0, a0, 1);
	string_name_new(&name_a1, a1, 1);
	string_name_new(&name_a2, a2, 1);
	string_name_new(&name_a3, a3, 1);

	GDExtensionPropertyInfo arguments[4];
	arguments[0] = pba_property(&name_a0);
	arguments[1] = int_property(&name_a1);
	arguments[2] = int_property(&name_a2);
	arguments[3] = int_property(&name_a3);
	GDExtensionClassMethodArgumentMetadata metadata[4] = { GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE,
		GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE, GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE,
		GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE };
	GDExtensionPropertyInfo return_info = pba_property(&name_empty);

	GDExtensionClassMethodInfo info;
	info.name = &name_method;
	info.method_userdata = NULL;
	info.call_func = call;
	info.ptrcall_func = ptrcall;
	info.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT;
	info.has_return_value = 1;
	info.return_value_info = &return_info;
	info.return_value_metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
	info.argument_count = 4;
	info.arguments_info = arguments;
	info.arguments_metadata = metadata;
	info.default_argument_count = 0;
	info.default_arguments = NULL;
	if (owner == &name_class) return_info.type = GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR2_ARRAY;
	register_method(library, owner, &info);
}

/* D2Blit's second method: four PackedByteArrays and seven ints in, a PackedByteArray out. */
static void bind_compose(const char *method, GDExtensionClassMethodCall call, GDExtensionClassMethodPtrCall ptrcall,
		const char *a0, const char *a1, const char *a2, const char *a3, const char *a4, const char *a5,
		const char *a6, const char *a7, const char *a8, const char *a9, const char *a10) {
	D2StringName name_method;
	D2StringName name_a[11];
	const char *names[11] = { a0, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10 };
	string_name_new(&name_method, method, 1);
	for (int i = 0; i < 11; i++) {
		string_name_new(&name_a[i], names[i], 1);
	}

	GDExtensionPropertyInfo arguments[11];
	for (int i = 0; i < 4; i++) {
		arguments[i] = pba_property(&name_a[i]);
	}
	for (int i = 4; i < 11; i++) {
		arguments[i] = int_property(&name_a[i]);
	}
	GDExtensionClassMethodArgumentMetadata metadata[11] = { GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE,
		GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE, GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE,
		GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE, GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE,
		GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE, GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE,
		GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE, GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE,
		GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE, GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE };
	GDExtensionPropertyInfo return_info = pba_property(&name_empty);

	GDExtensionClassMethodInfo info;
	info.name = &name_method;
	info.method_userdata = NULL;
	info.call_func = call;
	info.ptrcall_func = ptrcall;
	info.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT;
	info.has_return_value = 1;
	info.return_value_info = &return_info;
	info.return_value_metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
	info.argument_count = 11;
	info.arguments_info = arguments;
	info.arguments_metadata = metadata;
	info.default_argument_count = 0;
	info.default_arguments = NULL;
	register_method(library, &name_blit, &info);
}

static void initialize(void *userdata, GDExtensionInitializationLevel level) {
	(void)userdata;
	if (level != GDEXTENSION_INITIALIZATION_SCENE) {
		return;
	}
	string_name_new(&name_class, "D2Opl", 1);
	string_name_new(&name_parent, "Object", 1);
	string_name_new(&name_empty, "", 1);
	string_name_new(&name_blit, "D2Blit", 1);
	string_new(&string_empty, "");

	GDExtensionClassCreationInfo6 info;
	info.is_virtual = 0;
	info.is_abstract = 0;
	info.is_exposed = 1;
	info.is_runtime = 0;
	info.icon_path = NULL;
	info.set_func = NULL;
	info.get_func = NULL;
	info.get_property_list_func = NULL;
	info.free_property_list_func = NULL;
	info.property_can_revert_func = NULL;
	info.property_get_revert_func = NULL;
	info.validate_property_func = NULL;
	info.notification_func = NULL;
	info.to_string_func = NULL;
	info.reference_func = NULL;
	info.unreference_func = NULL;
	info.create_instance_func = create_instance;
	info.free_instance_func = free_instance;
	info.recreate_instance_func = NULL;
	info.get_virtual_func = NULL;
	info.get_virtual_call_data_func = NULL;
	info.call_virtual_with_data_func = NULL;
	info.class_userdata = NULL;
	register_class(library, &name_class, &name_parent, &info);

	bind("write", write_call, write_ptrcall, 2, "reg", "value", 0);
	bind("sample", sample_call, sample_ptrcall, 0, "", "", 1);
	bind("reset", reset_call, reset_ptrcall, 0, "", "", 0);

	GDExtensionClassCreationInfo6 blit_info;
	blit_info.is_virtual = 0;
	blit_info.is_abstract = 0;
	blit_info.is_exposed = 1;
	blit_info.is_runtime = 0;
	blit_info.icon_path = NULL;
	blit_info.set_func = NULL;
	blit_info.get_func = NULL;
	blit_info.get_property_list_func = NULL;
	blit_info.free_property_list_func = NULL;
	blit_info.property_can_revert_func = NULL;
	blit_info.property_get_revert_func = NULL;
	blit_info.validate_property_func = NULL;
	blit_info.notification_func = NULL;
	blit_info.to_string_func = NULL;
	blit_info.reference_func = NULL;
	blit_info.unreference_func = NULL;
	blit_info.create_instance_func = blit_create_instance;
	blit_info.free_instance_func = blit_free_instance;
	blit_info.recreate_instance_func = NULL;
	blit_info.get_virtual_func = NULL;
	blit_info.get_virtual_call_data_func = NULL;
	blit_info.call_virtual_with_data_func = NULL;
	blit_info.class_userdata = NULL;
	register_class(library, &name_blit, &name_parent, &blit_info);

	bind_block(&name_class, "render_block", audio_call, audio_ptrcall, "commands", "frames", "music", "effects");
	bind_block(&name_blit, "planes", planes_call, planes_ptrcall, "src", "src_off", "pitch", "rows");
	bind_compose("compose", compose_call, compose_ptrcall,
			"p0", "p1", "p2", "p3", "display_start", "stride", "split", "pan", "compat", "y0", "y1");
}

static void deinitialize(void *userdata, GDExtensionInitializationLevel level) {
	(void)userdata;
	(void)level;
}

D2_EXPORT GDExtensionBool d2opl_init(GDExtensionInterfaceGetProcAddress get_proc, GDExtensionClassLibraryPtr p_library,
		GDExtensionInitialization *r_initialization) {
	library = p_library;
	string_name_new = (GDExtensionInterfaceStringNameNewWithLatin1Chars)get_proc("string_name_new_with_latin1_chars");
	string_new = (GDExtensionInterfaceStringNewWithLatin1Chars)get_proc("string_new_with_latin1_chars");
	register_class = (GDExtensionInterfaceClassdbRegisterExtensionClass6)get_proc("classdb_register_extension_class6");
	register_method =
			(GDExtensionInterfaceClassdbRegisterExtensionClassMethod)get_proc("classdb_register_extension_class_method");
	construct_object = (GDExtensionInterfaceClassdbConstructObject3)get_proc("classdb_construct_object3");
	object_set_instance = (GDExtensionInterfaceObjectSetInstance)get_proc("object_set_instance");
	mem_alloc = (GDExtensionInterfaceMemAlloc)get_proc("mem_alloc");
	mem_free = (GDExtensionInterfaceMemFree)get_proc("mem_free");
	GDExtensionInterfaceGetVariantFromTypeConstructor get_from =
			(GDExtensionInterfaceGetVariantFromTypeConstructor)get_proc("get_variant_from_type_constructor");
	GDExtensionInterfaceGetVariantToTypeConstructor get_to =
			(GDExtensionInterfaceGetVariantToTypeConstructor)get_proc("get_variant_to_type_constructor");

	/* An older Godot lacks some of these; the game then runs without this
	 * library, and so without AdLib sound, and says so. */
	if (!string_name_new || !string_new || !register_class || !register_method || !construct_object
			|| !object_set_instance || !mem_alloc || !mem_free || !get_from || !get_to) {
		return 0;
	}
	variant_from_int = get_from(GDEXTENSION_VARIANT_TYPE_INT);
	int_from_variant = get_to(GDEXTENSION_VARIANT_TYPE_INT);
	variant_from_pba = get_from(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
	pba_from_variant = get_to(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
	pba_index = (GDExtensionInterfacePackedByteArrayOperatorIndex)get_proc("packed_byte_array_operator_index");
	pba_index_const = (GDExtensionInterfacePackedByteArrayOperatorIndexConst)get_proc("packed_byte_array_operator_index_const");
	GDExtensionInterfaceVariantGetPtrBuiltinMethod get_builtin =
			(GDExtensionInterfaceVariantGetPtrBuiltinMethod)get_proc("variant_get_ptr_builtin_method");
	GDExtensionInterfaceVariantGetPtrConstructor get_ctor =
			(GDExtensionInterfaceVariantGetPtrConstructor)get_proc("variant_get_ptr_constructor");
	GDExtensionInterfaceVariantGetPtrDestructor get_dtor =
			(GDExtensionInterfaceVariantGetPtrDestructor)get_proc("variant_get_ptr_destructor");
	if (get_ctor != NULL && get_dtor != NULL) {
		stereo_new = get_ctor(GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR2_ARRAY, 0);
		stereo_free = get_dtor(GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR2_ARRAY);
		pba_new = get_ctor(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, 0);
		pba_free = get_dtor(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
	}
	if (get_builtin != NULL) {
		D2StringName name_size;
		D2StringName name_resize;
		string_name_new(&name_size, "size", 1);
		string_name_new(&name_resize, "resize", 1);
		stereo_resize = get_builtin(GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR2_ARRAY, &name_resize, 848867239);
		pba_size = get_builtin(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, &name_size, 3173160232);
		pba_resize = get_builtin(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, &name_resize, 848867239);
	}
	variant_from_stereo = get_from(GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR2_ARRAY);
	stereo_index = (GDExtensionInterfacePackedVector2ArrayOperatorIndex)get_proc("packed_vector2_array_operator_index");
	if (!variant_from_stereo || !stereo_index || !stereo_resize || !stereo_new || !stereo_free) return 0;
	if (variant_from_pba == NULL || pba_from_variant == NULL || pba_index == NULL || pba_index_const == NULL
			|| pba_size == NULL || pba_resize == NULL || pba_new == NULL || pba_free == NULL) {
		return 0;
	}

	r_initialization->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
	r_initialization->userdata = NULL;
	r_initialization->initialize = initialize;
	r_initialization->deinitialize = deinitialize;
	return 1;
}
