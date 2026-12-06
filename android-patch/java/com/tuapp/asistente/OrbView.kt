package com.tuapp.asistente

import androidx.compose.animation.core.*
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay

@Composable
fun OrbView(state: String, modifier: Modifier = Modifier) {
    val infiniteTransition = rememberInfiniteTransition(label = "orb")

    val breathScale by infiniteTransition.animateFloat(
        initialValue = 1f,
        targetValue = 1.04f,
        animationSpec = infiniteRepeatable(
            animation = tween(2200, easing = FastOutSlowInEasing),
            repeatMode = RepeatMode.Reverse
        ),
        label = "breath"
    )

    val blinkAlpha by infiniteTransition.animateFloat(
        initialValue = 1f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(
            animation = keyframes {
                durationMillis = 5500
                1f at 0
                1f at 4900
                0.1f at 5100
                1f at 5300
            }
        ),
        label = "blink"
    )

    val glowAlpha by infiniteTransition.animateFloat(
        initialValue = 0f,
        targetValue = if (state == "speaking") 0.8f else 0.3f,
        animationSpec = infiniteRepeatable(
            animation = tween(400, easing = LinearEasing),
            repeatMode = RepeatMode.Reverse
        ),
        label = "glow"
    )

    Canvas(modifier = modifier.size(160.dp)) {
        val canvasSize = size.minDimension
        val center = Offset(size.width / 2, size.height / 2)
        val baseRadius = canvasSize * 0.45f * breathScale

        if (state == "listening" || state == "thinking" || state == "speaking") {
            drawCircle(
                color = Color(0xFF7AA7FF).copy(alpha = glowAlpha),
                radius = baseRadius * 1.2f,
                center = center
            )
        }

        drawCircle(
            color = Color.White,
            radius = baseRadius,
            center = center
        )

        val innerWidth = baseRadius * 1.3f
        val innerHeight = baseRadius * 0.85f
        val innerTopLeft = Offset(center.x - innerWidth / 2, center.y - innerHeight / 2)

        drawOval(
            color = Color.Black,
            topLeft = innerTopLeft,
            size = Size(innerWidth, innerHeight)
        )

        val eyeWidth = baseRadius * 0.15f
        val eyeHeight = baseRadius * 0.35f * blinkAlpha
        val eyeOffsetY = if (state == "thinking") -baseRadius * 0.15f else 0f
        val eyeOffsetX = if (state == "thinking") baseRadius * 0.15f else 0f

        val eyeTopLeftY = center.y - eyeHeight / 2 + eyeOffsetY

        drawOval(
            color = Color.White,
            topLeft = Offset(center.x - baseRadius * 0.35f - eyeWidth / 2 + eyeOffsetX, eyeTopLeftY),
            size = Size(eyeWidth, eyeHeight)
        )
        drawOval(
            color = Color.White,
            topLeft = Offset(center.x + baseRadius * 0.35f - eyeWidth / 2 + eyeOffsetX, eyeTopLeftY),
            size = Size(eyeWidth, eyeHeight)
        )
    }
}