// SPDX-License-Identifier: GPL-3.0-only
package io.github.hypercar.core

import kotlin.math.abs

private data class Screen(
    val name: String, val w: Int, val h: Int, val safe: TranscodeRect, val sw: Int, val sh: Int,
)

fun main() {
    val screens = listOf(
        Screen("wide_16_9", 1280, 720, TranscodeRect(0, 0, 1280, 720), 1280, 720),
        Screen("ultrawide", 1920, 720, TranscodeRect(0, 0, 1920, 720), 1280, 720),
        Screen("wide_asymmetric_inset", 1920, 864, TranscodeRect(13, 6, 1861, 834), 1920, 1080),
        Screen("compact_4_3", 1024, 768, TranscodeRect(0, 0, 1024, 768), 1280, 720),
        Screen("portrait", 720, 1280, TranscodeRect(12, 39, 696, 1190), 1080, 1920),
        Screen("ultrawide_portrait_input", 1920, 720, TranscodeRect(20, 16, 1880, 688), 1080, 1920),
        // Huawei nominal physical display sizes as synthetic input; not captured phone frames.
        Screen("pura_outer_landscape", 1920, 720, TranscodeRect(20, 16, 1880, 688), 1848, 1264),
        Screen("pura_outer_portrait", 1920, 720, TranscodeRect(20, 16, 1880, 688), 1264, 1848),
        Screen("pura_inner_landscape", 1920, 720, TranscodeRect(20, 16, 1880, 688), 2584, 1828),
        Screen("pura_inner_portrait", 1920, 720, TranscodeRect(20, 16, 1880, 688), 1828, 2584),
        Screen("pura_outer_compact", 1280, 480, TranscodeRect(12, 8, 1256, 464), 1848, 1264),
        Screen("pura_inner_compact", 1280, 480, TranscodeRect(12, 8, 1256, 464), 2584, 1828),
    )
    println("name,screen_w,screen_h,safe_x,safe_y,safe_w,safe_h,source_w,source_h,content_x,content_y,content_w,content_h")
    for ((name, w, h, safe, sw, sh) in screens) {
        val picture = TranscodeRect(0, 0, sw, sh)
        val content = safe.forSource(picture, fill = false)
        check(content.width > 0 && content.height > 0)
        check(content.x >= safe.x && content.y >= safe.y)
        check(content.x + content.width <= safe.x + safe.width && content.y + content.height <= safe.y + safe.height)
        check(abs(content.width.toLong() * sh - content.height.toLong() * sw) <= maxOf(sw, sh))
        check(safe.forSource(picture, fill = true) == safe)
        println(listOf(name, w, h, safe.x, safe.y, safe.width, safe.height, sw, sh,
            content.x, content.y, content.width, content.height).joinToString(","))
    }
    check(TranscodeRect.decoderCrop(1280, 720, 0, 5, 1279, 714) == TranscodeRect(0, 5, 1280, 710))
    check(TranscodeRect.decoderCrop(1280, 720, 0, 5, 1280, 714) == null)
}
