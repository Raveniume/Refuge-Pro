package com.refuge.next.material

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material.Text
import androidx.activity.compose.BackHandler
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.EaseInOutCubic
import androidx.compose.animation.core.tween
import androidx.compose.ui.graphics.graphicsLayer
import kotlinx.coroutines.launch
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.zIndex
import androidx.compose.ui.unit.dp
import com.refuge.next.design.RefugePalette
import com.refuge.next.design.RefugeTypography
import com.refuge.next.design.refugeContinuousShape

@Composable
fun RefugeDialog(
    backdrop: com.kyant.backdrop.backdrops.LayerBackdrop,
    palette: RefugePalette,
    title: String,
    body: String,
    primaryLabel: String,
    onDismiss: () -> Unit,
    onPrimary: () -> Unit,
) {
    val pageBackdrop = LocalPageOverlayBackdrop.current ?: backdrop
    val motionEnabled = LocalMotionEnabled.current
    val scope = rememberCoroutineScope()
    val progress = remember { Animatable(0f) }
    var closing by remember { mutableStateOf(false) }
    fun dismissAnimated(after: () -> Unit = {}) {
        if (!closing) {
            closing = true
            scope.launch {
                if (motionEnabled) progress.animateTo(0f, tween(210, easing = EaseInOutCubic)) else progress.snapTo(0f)
                after()
                onDismiss()
            }
        }
    }
    LaunchedEffect(Unit) {
        if (motionEnabled) progress.animateTo(1f, tween(330, easing = EaseInOutCubic)) else progress.snapTo(1f)
    }
    BackHandler(onBack = { dismissAnimated() })
    Box(
        Modifier.fillMaxSize().background(palette.scrim.copy(alpha = palette.scrim.alpha * progress.value)).zIndex(5f),
        contentAlignment = Alignment.Center,
    ) {
        ModalGlassScope(
            modifier = Modifier.fillMaxWidth(.88f).padding(20.dp)
                .graphicsLayer {
                    val eased = progress.value
                    val scale = .94f + eased * .06f
                    scaleX = scale
                    scaleY = scale
                    translationY = (1f - eased) * 12.dp.toPx()
                }
                .testTag("refuge-dialog").semantics { paneTitle = title },
            underlay = pageBackdrop,
            base = {
                RefugeLiquidGlass(
                    backdrop = pageBackdrop,
                    palette = palette,
                    modifier = Modifier.matchParentSize(),
                    radius = 24.dp,
                    surface = palette.contentSurfaceStrong,
                    surfaceAlpha = .84f,
                    blurRadius = 12.dp,
                ) {}
            },
            content = { modalBackdrop ->
                Column(Modifier.padding(24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(title, style = RefugeTypography.title(palette))
                    Text(body, style = RefugeTypography.body(palette))
                    Row(
                        Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.End,
                    ) {
                        RefugeGlassControl(
                            backdrop = modalBackdrop,
                            palette = palette,
                            onClick = {
                                dismissAnimated(onPrimary)
                            },
                            contentDescription = primaryLabel,
                            padding = androidx.compose.foundation.layout.PaddingValues(
                                horizontal = 18.dp,
                                vertical = 10.dp,
                            ),
                        ) {
                            Text(primaryLabel, style = RefugeTypography.body(palette))
                        }
                    }
                }
            },
        )
    }
}
