package ing.yushu.f50pro.ui

import android.graphics.RenderEffect
import android.graphics.RuntimeShader
import android.graphics.Shader
import android.os.Build
import android.view.HapticFeedbackConstants
import android.view.View
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import kotlin.math.abs
import kotlin.math.min

// ============================================================================
// Android Native Liquid Glass Foundation (Kotlin + Jetpack Compose + AGSL GPU)
// ============================================================================

private const val LIQUID_GLASS_AGSL_SHADER = """
    uniform shader content;
    uniform float2 resolution;
    uniform float cornerRadius;
    uniform float refractionStrength;
    uniform float chromaticOffset;
    uniform float rimBoost;
    uniform float isDark;

    float sdRoundedBox(float2 p, float2 b, float r) {
        float2 q = abs(p) - b + float2(r);
        return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
    }

    half4 main(float2 fragCoord) {
        float2 halfSize = resolution * 0.5;
        float r = min(cornerRadius, min(halfSize.x, halfSize.y));
        float2 p = fragCoord - halfSize;
        float dist = sdRoundedBox(p, halfSize, r);

        float edgeBand = max(10.0, min(resolution.x, resolution.y) * 0.22);
        float rimFactor = clamp(1.0 - (-dist / edgeBand), 0.0, 1.0);
        float lensCurve = rimFactor * rimFactor;

        float2 eps = float2(1.5, 0.0);
        float2 grad = float2(
            sdRoundedBox(p + eps.xy, halfSize, r) - sdRoundedBox(p - eps.xy, halfSize, r),
            sdRoundedBox(p + eps.yx, halfSize, r) - sdRoundedBox(p - eps.yx, halfSize, r)
        );
        float gradLen = max(length(grad), 0.0001);
        float2 normal = grad / gradLen;

        float2 refractOffset = -normal * (lensCurve * refractionStrength);
        float2 disp = normal * (lensCurve * chromaticOffset);

        half4 sampleR = content.eval(clamp(fragCoord + refractOffset + disp, float2(0.0), resolution));
        half4 sampleG = content.eval(clamp(fragCoord + refractOffset, float2(0.0), resolution));
        half4 sampleB = content.eval(clamp(fragCoord + refractOffset - disp, float2(0.0), resolution));
        half4 glassColor = half4(sampleR.r, sampleG.g, sampleB.b, 1.0);

        half3 tintColor = isDark > 0.5 ? half3(0.11, 0.12, 0.16) : half3(0.98, 0.99, 1.0);
        float tintAlpha = isDark > 0.5 ? 0.34 : 0.42;
        glassColor.rgb = mix(glassColor.rgb, tintColor, tintAlpha);

        float fresnel = pow(rimFactor, 3.0);
        float topLight = clamp(-normal.y * 0.75 - normal.x * 0.25 + 0.35, 0.0, 1.0);
        float bottomBounce = clamp(normal.y * 0.55 + 0.15, 0.0, 1.0);
        float spec = fresnel * (topLight * (0.55 + rimBoost) + bottomBounce * 0.16);
        glassColor.rgb += half3(spec);

        return glassColor;
    }
"""

class SquircleShape(
    private val cornerRadius: Dp,
    private val smoothing: Float = 0.6f
) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val r = min(with(density) { cornerRadius.toPx() }, min(size.width, size.height) / 2f)
        val s = smoothing.coerceIn(0f, 1f)
        val ext = r * (1f + s * 0.52f)
        val cp = r * (0.448f - s * 0.18f)
        val w = size.width
        val h = size.height

        val path = Path().apply {
            moveTo(ext.coerceAtMost(w / 2f), 0f)
            lineTo((w - ext).coerceAtLeast(w / 2f), 0f)
            cubicTo(w - cp, 0f, w, cp, w, ext.coerceAtMost(h / 2f))
            lineTo(w, (h - ext).coerceAtLeast(h / 2f))
            cubicTo(w, h - cp, w - cp, h, (w - ext).coerceAtLeast(w / 2f), h)
            lineTo(ext.coerceAtMost(w / 2f), h)
            cubicTo(cp, h, 0f, h - cp, 0f, (h - ext).coerceAtLeast(h / 2f))
            lineTo(0f, ext.coerceAtMost(h / 2f))
            cubicTo(0f, cp, cp, 0f, ext.coerceAtMost(w / 2f), 0f)
            close()
        }
        return Outline.Generic(path)
    }
}

object LiquidMotion {
    fun <T> snappy() = spring<T>(dampingRatio = 0.86f, stiffness = Spring.StiffnessMedium)
    fun <T> fluid() = spring<T>(dampingRatio = 0.82f, stiffness = Spring.StiffnessMediumLow)
}

object LiquidGlassHaptics {
    fun selection(view: View) {
        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            HapticFeedbackConstants.SEGMENT_TICK
        } else {
            HapticFeedbackConstants.CLOCK_TICK
        }
        view.performHapticFeedback(code)
    }

    fun lightImpact(view: View) {
        view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
    }

    fun success(view: View) {
        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            HapticFeedbackConstants.CONFIRM
        } else {
            HapticFeedbackConstants.CONTEXT_CLICK
        }
        view.performHapticFeedback(code)
    }

    fun reject(view: View) {
        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            HapticFeedbackConstants.REJECT
        } else {
            HapticFeedbackConstants.LONG_PRESS
        }
        view.performHapticFeedback(code)
    }
}

fun Modifier.captureLiquidBackdrop(backdropLayer: GraphicsLayer): Modifier = this.drawWithContent {
    backdropLayer.record {
        this@drawWithContent.drawContent()
    }
    drawLayer(backdropLayer)
}

@Composable
fun LiquidGlassSurface(
    backdropLayer: GraphicsLayer,
    modifier: Modifier = Modifier,
    cornerRadius: Dp = 22.dp,
    blurRadius: Dp = 18.dp,
    tintOverlay: Color? = null,
    interactive: Boolean = true,
    isPressed: Boolean = false,
    content: @Composable BoxScope.() -> Unit
) {
    val isDark = isSystemInDarkTheme()
    val density = LocalDensity.current
    val shape = remember(cornerRadius) { SquircleShape(cornerRadius) }
    var positionInRoot by remember { mutableStateOf(Offset.Zero) }
    var surfaceSize by remember { mutableStateOf(Size.Zero) }

    val scale by animateFloatAsState(
        targetValue = if (interactive && isPressed) 0.97f else 1f,
        animationSpec = LiquidMotion.snappy(),
        label = "glassPressScale"
    )
    val rimBoost by animateFloatAsState(
        targetValue = if (interactive && isPressed) 0.22f else 0f,
        animationSpec = LiquidMotion.snappy(),
        label = "glassRimBoost"
    )

    val blurPx = with(density) { blurRadius.toPx() }
    val radiusPx = with(density) { cornerRadius.toPx() }
    val refractionPx = with(density) { 9.dp.toPx() }
    val chromaticPx = with(density) { 1.3.dp.toPx() }

    val shader = remember {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            RuntimeShader(LIQUID_GLASS_AGSL_SHADER)
        } else null
    }

    Box(
        modifier = modifier
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .onGloballyPositioned { coords ->
                positionInRoot = coords.positionInRoot()
                surfaceSize = Size(coords.size.width.toFloat(), coords.size.height.toFloat())
            }
            .clip(shape)
    ) {
        Box(
            modifier = Modifier
                .matchParentSize()
                .graphicsLayer {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && shader != null && surfaceSize.width > 1f && surfaceSize.height > 1f) {
                        shader.setFloatUniform("resolution", surfaceSize.width, surfaceSize.height)
                        shader.setFloatUniform("cornerRadius", radiusPx)
                        shader.setFloatUniform("refractionStrength", refractionPx)
                        shader.setFloatUniform("chromaticOffset", chromaticPx)
                        shader.setFloatUniform("rimBoost", rimBoost)
                        shader.setFloatUniform("isDark", if (isDark) 1f else 0f)
                        val blur = RenderEffect.createBlurEffect(blurPx, blurPx, Shader.TileMode.CLAMP)
                        val refract = RenderEffect.createRuntimeShaderEffect(shader, "content")
                        renderEffect = RenderEffect.createChainEffect(refract, blur).asComposeRenderEffect()
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        renderEffect = RenderEffect.createBlurEffect(blurPx, blurPx, Shader.TileMode.CLAMP).asComposeRenderEffect()
                    }
                }
                .drawWithContent {
                    translate(left = -positionInRoot.x, top = -positionInRoot.y) {
                        drawLayer(backdropLayer)
                    }
                }
                .then(
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                        Modifier.background(if (isDark) Color(0xCC1E2026) else Color(0xD8F8F9FC))
                    } else Modifier
                )
        )

        if (tintOverlay != null) {
            Box(
                modifier = Modifier
                    .matchParentSize()
                    .background(tintOverlay)
            )
        }

        Box(
            modifier = Modifier
                .matchParentSize()
                .border(
                    width = 0.75.dp,
                    brush = Brush.verticalGradient(
                        colors = if (isDark) {
                            listOf(Color.White.copy(alpha = 0.28f), Color.White.copy(alpha = 0.08f))
                        } else {
                            listOf(Color.White.copy(alpha = 0.85f), Color.Black.copy(alpha = 0.08f))
                        }
                    ),
                    shape = shape
                )
        )

        content()
    }
}

@Composable
fun FloatingGlassModeBar(
    modes: List<Pair<String, ImageVector>>,
    selectedIndex: Int,
    backdropLayer: GraphicsLayer,
    onSelect: (Int) -> Unit,
    modifier: Modifier = Modifier
) {
    val view = LocalView.current
    var dragAccumulator by remember { mutableStateOf(0f) }

    LiquidGlassSurface(
        backdropLayer = backdropLayer,
        cornerRadius = 28.dp,
        interactive = true,
        modifier = modifier
            .height(58.dp)
            .pointerInput(selectedIndex, modes.size) {
                detectHorizontalDragGestures(
                    onDragStart = { dragAccumulator = 0f },
                    onHorizontalDrag = { _, dragAmount -> dragAccumulator += dragAmount },
                    onDragEnd = {
                        if (abs(dragAccumulator) > 48f) {
                            val delta = if (dragAccumulator < 0f) 1 else -1
                            val target = (selectedIndex + delta).coerceIn(0, modes.lastIndex)
                            if (target != selectedIndex) {
                                LiquidGlassHaptics.selection(view)
                                onSelect(target)
                            }
                        }
                        dragAccumulator = 0f
                    }
                )
            }
    ) {
        BoxWithConstraints(
            modifier = Modifier
                .fillMaxSize()
                .padding(5.dp)
        ) {
            val slotWidth = maxWidth / modes.size.coerceAtLeast(1)
            val pillOffset by animateDpAsState(
                targetValue = slotWidth * selectedIndex,
                animationSpec = LiquidMotion.snappy(),
                label = "activePillOffset"
            )

            Box(
                modifier = Modifier
                    .offset(x = pillOffset)
                    .width(slotWidth)
                    .fillMaxHeight()
                    .clip(CircleShape)
                    .background(MaterialTheme.colorScheme.primary)
            )

            Row(
                modifier = Modifier.fillMaxSize(),
                horizontalArrangement = Arrangement.SpaceEvenly,
                verticalAlignment = Alignment.CenterVertically
            ) {
                modes.forEachIndexed { index, (title, icon) ->
                    val isSelected = index == selectedIndex
                    val interaction = remember { MutableInteractionSource() }
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .clip(CircleShape)
                            .clickable(interactionSource = interaction, indication = null) {
                                if (!isSelected) {
                                    LiquidGlassHaptics.selection(view)
                                    onSelect(index)
                                }
                            },
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center
                    ) {
                        Icon(
                            imageVector = icon,
                            contentDescription = title,
                            tint = if (isSelected) Color.White else MaterialTheme.colorScheme.onSurface,
                            modifier = Modifier.size(17.dp)
                        )
                        Text(
                            text = title,
                            fontSize = 10.sp,
                            fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Medium,
                            color = if (isSelected) Color.White else MaterialTheme.colorScheme.onSurface,
                            maxLines = 1
                        )
                    }
                }
            }
        }
    }
}

@Composable
fun GlassControlTile(
    backdropLayer: GraphicsLayer,
    icon: ImageVector,
    tint: Color,
    title: String,
    subtitle: String,
    isOn: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    val view = LocalView.current
    LiquidGlassSurface(
        backdropLayer = backdropLayer,
        cornerRadius = 18.dp,
        tintOverlay = if (isOn) tint.copy(alpha = 0.14f) else null,
        modifier = modifier
            .heightIn(min = 66.dp)
            .clickable {
                LiquidGlassHaptics.lightImpact(view)
                onClick()
            }
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 11.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Box(
                modifier = Modifier
                    .size(34.dp)
                    .clip(CircleShape)
                    .background(if (isOn) tint else tint.copy(alpha = 0.16f)),
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = icon,
                    contentDescription = title,
                    tint = if (isOn) Color.White else tint,
                    modifier = Modifier.size(18.dp)
                )
            }
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = title,
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = MaterialTheme.colorScheme.onSurface,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Text(
                    text = subtitle,
                    fontSize = 11.sp,
                    color = if (isOn) tint else MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
            Box(
                modifier = Modifier
                    .size(8.dp)
                    .clip(CircleShape)
                    .background(if (isOn) tint else MaterialTheme.colorScheme.onSurface.copy(alpha = 0.16f))
            )
        }
    }
}
