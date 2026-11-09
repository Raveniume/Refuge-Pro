package com.refuge.next.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.refuge.next.R
import com.refuge.next.data.*
import com.refuge.next.design.*
import com.refuge.next.material.*

internal data class EquipmentGroup(val key: String, val chinese: String, val english: String)

internal fun equipmentGroup(slot: ErkulSlot): EquipmentGroup = when (slot.item?.optString("type")
    ?: slot.port.objects("accepts").firstOrNull()?.optString("type")) {
    "WeaponGun", "Turret", "TurretBase", "WeaponMount" -> EquipmentGroup("armament", "武器", "Armament")
    "Missile", "MissileLauncher", "Bomb", "BombLauncher" -> EquipmentGroup("ordnance", "弹药", "Ordnance")
    "Shield", "ShieldController" -> EquipmentGroup("shields", "护盾", "Shields")
    "PowerPlant" -> EquipmentGroup("power", "发电机", "Power plant")
    "Cooler" -> EquipmentGroup("coolers", "散热器", "Coolers")
    "QuantumDrive", "JumpDrive", "FlightController", "Engine" -> EquipmentGroup("flight", "航行", "Flight systems")
    "Radar" -> EquipmentGroup("radar", "雷达", "Radar")
    "LifeSupport", "LifeSupportGenerator" -> EquipmentGroup("life", "维生", "Life support")
    else -> EquipmentGroup("other", "其他设备", "Equipment")
}

internal fun equipmentIcon(slot: ErkulSlot): Int = when (slot.item?.optString("type")
    ?: slot.port.objects("accepts").firstOrNull()?.optString("type")) {
    "WeaponGun", "Turret", "TurretBase" -> R.drawable.erkul_power_weapons
    "WeaponMount" -> R.drawable.erkul_power_mounts
    "Missile", "MissileLauncher" -> R.drawable.erkul_power_missiles
    "Bomb", "BombLauncher" -> R.drawable.erkul_power_bombs
    "Shield", "ShieldController" -> R.drawable.erkul_power_shields
    "PowerPlant" -> R.drawable.erkul_power_power_plant_output
    "Cooler" -> R.drawable.erkul_power_coolers
    "Engine", "FlightController" -> R.drawable.erkul_power_engines
    "QuantumDrive", "JumpDrive" -> R.drawable.erkul_power_quantum_drives
    "Radar" -> R.drawable.erkul_power_radars
    else -> R.drawable.erkul_power_life_support
}

/** One card per hardpoint, including empty slots and repeated identical components. */
@Composable
internal fun ErkulEquipmentCard(
    backdrop: com.kyant.backdrop.backdrops.LayerBackdrop,
    palette: RefugePalette, slot: ErkulSlot, enabled: Boolean,
    onChoose: () -> Unit, onDetail: () -> Unit, onToggle: () -> Unit,
    onRemove: () -> Unit, onRestore: () -> Unit,
    clustered: Boolean = false,
) {
    val item = slot.item
    val editable = slot.port.obj("flags").optBoolean("editable") &&
        !slot.port.obj("flags").optBoolean("uneditable")
    var expanded by remember(slot.path) { mutableStateOf(true) }
    val cardModifier = Modifier.fillMaxWidth()
        .padding(start = if (clustered) 0.dp else (slot.depth.coerceAtMost(2) * 10).dp)
        .testTag("equipment:${slot.path}")
    val content: @Composable () -> Unit = {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(painterResource(equipmentIcon(slot)), null, tint = palette.accent, modifier = Modifier.size(24.dp))
                Text(item?.let { "S${it.optInt("size")}" } ?: "S${slot.port.optInt("maxSize")}",
                    style = RefugeTypography.headline(palette).copy(color = palette.accent),
                    modifier = Modifier.background(palette.accentSoft, refugeContinuousShape(7.dp)).padding(6.dp))
                Column(Modifier.weight(1f)) {
                    val englishName = item?.itemName()
                    val displayName = item?.let { translatedGameItemName(it.itemName(), it.optString("className")) } ?: "空槽"
                    Text(displayName,
                        style = RefugeTypography.headline(palette), maxLines = 2, overflow = TextOverflow.Ellipsis)
                    if (englishName != null && englishName != displayName) {
                        Text(englishName, style = RefugeTypography.caption(palette), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    Text(erkulPortLabel(slot), style = RefugeTypography.caption(palette))
                }
                RefugeQuietControl(
                    backdrop = backdrop,
                    palette = palette,
                    onClick = onChoose,
                    contentDescription = if (editable) "更换组件" else "固定组件",
                    padding = PaddingValues(horizontal = 10.dp, vertical = 7.dp),
                    optical = false,
                ) {
                    Text(if (editable) "更换" else "固定", color = if (editable) palette.accent else palette.textMuted,
                        style = RefugeTypography.caption(palette))
                }
                RefugeQuietControl(
                    backdrop = backdrop,
                    palette = palette,
                    onClick = { expanded = !expanded },
                    contentDescription = if (expanded) "收起组件详情" else "展开组件详情",
                    padding = PaddingValues(8.dp),
                    optical = false,
                ) {
                    Icon(RefugeIcons.chevron, null, tint = palette.textMuted,
                        modifier = Modifier.size(18.dp).then(if (expanded) Modifier else Modifier.rotate(180f)))
                }
            }
            if (expanded && item != null) {
                val rows = erkulComponentRows(item).filter { it.first !in setOf("规格", "质量", "组件生命值") }
                val columns = if (androidx.compose.ui.platform.LocalDensity.current.fontScale > 1.2f) 2 else 3
                rows.take(6).chunked(columns).forEach { pair ->
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        pair.forEach { (label, value) ->
                            Column(Modifier.weight(1f).background(palette.contentSurfaceStrong, refugeContinuousShape(7.dp)).padding(8.dp)) {
                                Text(label.removeSuffix("（额定）"), style = RefugeTypography.caption(palette))
                                Text(value, style = RefugeTypography.headline(palette))
                            }
                        }
                    }
                }
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf(
                        Triple("详情", onDetail, true),
                        Triple(if (enabled) "停用" else "启用", onToggle, true),
                        Triple("原厂", onRestore, editable),
                        Triple("卸下", onRemove, editable),
                    ).forEach { (label, action, active) ->
                        RefugeQuietControl(
                            backdrop = backdrop,
                            palette = palette,
                            onClick = action,
                            contentDescription = label,
                            modifier = Modifier.weight(1f),
                            padding = PaddingValues(horizontal = 4.dp, vertical = 7.dp),
                            optical = false,
                        ) { Text(label, color = if (active) if (label == "卸下") palette.error else palette.accent else palette.textMuted,
                            style = RefugeTypography.caption(palette), maxLines = 1) }
                    }
                }
            } else if (expanded) {
                RefugeQuietControl(
                    backdrop = backdrop, palette = palette,
                    onClick = onRestore, contentDescription = "恢复原厂组件", modifier = Modifier.fillMaxWidth(),
                    optical = false,
                ) { Text("恢复原厂组件", color = if (editable) palette.accent else palette.textMuted, style = RefugeTypography.caption(palette)) }
            }
        }
    }
    if (clustered) {
        Box(cardModifier.padding(horizontal = 2.dp, vertical = 2.dp), content = { content() })
    } else {
        RefugeLightweightGlassSurface(palette, cardModifier, padding = PaddingValues(12.dp)) {
            content()
        }
    }
}

@Composable
internal fun ErkulEquipmentCluster(
    backdrop: com.kyant.backdrop.backdrops.LayerBackdrop,
    palette: RefugePalette,
    slots: List<ErkulSlot>,
    enabled: (ErkulSlot) -> Boolean,
    onChoose: (ErkulSlot) -> Unit,
    onDetail: (ErkulSlot) -> Unit,
    onToggle: (ErkulSlot) -> Unit,
    onRemove: (ErkulSlot) -> Unit,
    onRestore: (ErkulSlot) -> Unit,
) {
    RefugeLightweightGlassSurface(
        palette = palette,
        modifier = Modifier.fillMaxWidth().testTag("equipment-cluster:${slots.firstOrNull()?.path?.substringBefore('/') ?: "cluster"}"),
        padding = PaddingValues(horizontal = 10.dp, vertical = 8.dp),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Icon(painterResource(equipmentIcon(slots.first())), null, tint = palette.accent, modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(8.dp))
                Text("同一炮塔 / ${slots.size} 个组件", style = RefugeTypography.caption(palette).copy(color = palette.accent))
            }
            slots.forEachIndexed { index, slot ->
                ErkulEquipmentCard(
                    backdrop = backdrop,
                    palette = palette,
                    slot = slot,
                    enabled = enabled(slot),
                    onChoose = { onChoose(slot) },
                    onDetail = { onDetail(slot) },
                    onToggle = { onToggle(slot) },
                    onRemove = { onRemove(slot) },
                    onRestore = { onRestore(slot) },
                    clustered = true,
                )
                if (index != slots.lastIndex) {
                    Box(Modifier.fillMaxWidth().padding(horizontal = 4.dp).height(1.dp).background(palette.divider))
                }
            }
        }
    }
}
