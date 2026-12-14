package ing.yushu.f50pro.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.webkit.CookieManager
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.ui.viewinterop.AndroidView
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import ing.yushu.f50pro.data.ImportedConfigKind
import ing.yushu.f50pro.data.ProxyConfigImporter
import ing.yushu.f50pro.model.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun F50ProRootScreen(state: F50State) {
    val backdropLayer = rememberGraphicsLayer()
    val isDark = isSystemInDarkTheme()
    val view = LocalView.current

    val colorScheme = if (isDark) {
        darkColorScheme(
            primary = Color(0xFF8B5CF6),
            background = Color(0xFF0B0C10),
            surface = Color(0xFF15171E),
            surfaceVariant = Color(0xFF1F222C)
        )
    } else {
        lightColorScheme(
            primary = Color(0xFF7C3AED),
            background = Color(0xFFF3F4F8),
            surface = Color(0xFFFFFFFF),
            surfaceVariant = Color(0xFFEBECEF)
        )
    }

    MaterialTheme(colorScheme = colorScheme) {
        Box(modifier = Modifier.fillMaxSize()) {
            // 1. Living Ambient Canvas captured into GraphicsLayer for real-time AGSL glass refraction
            LivingBackdrop(
                wifiColor = if (state.isLiveOrDemo) state.snapshot.wifiLed.composeColor else Color.Gray,
                netColor = if (state.isLiveOrDemo) state.snapshot.netLed.composeColor else Color.Gray,
                modifier = Modifier
                    .fillMaxSize()
                    .captureLiquidBackdrop(backdropLayer)
            )

            // 2. Main Interactive Content
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .statusBarsPadding()
            ) {
                TopGlassHud(state = state, backdropLayer = backdropLayer)

                AnimatedContent(
                    targetState = state.isAdvancedMode,
                    transitionSpec = {
                        fadeIn(LiquidMotion.snappy()) togetherWith fadeOut(LiquidMotion.snappy())
                    },
                    modifier = Modifier.weight(1f),
                    label = "modeSwitch"
                ) { advanced ->
                    if (advanced) {
                        ProWorkspace(state = state, backdropLayer = backdropLayer)
                    } else {
                        SimpleBossScreen(state = state, backdropLayer = backdropLayer)
                    }
                }
            }

            // 3. Bottom Thumb-Zone Morphing Liquid Glass Dock
            Box(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .navigationBarsPadding()
                    .padding(horizontal = 16.dp, vertical = 10.dp)
            ) {
                if (state.isAdvancedMode) {
                    FloatingGlassModeBar(
                        modes = listOf(
                            "总览" to Icons.Rounded.CellTower,
                            "代理" to Icons.Rounded.Shield,
                            "网络" to Icons.Rounded.Wifi,
                            "短信" to Icons.Rounded.Sms,
                            "系统" to Icons.Rounded.Tune
                        ),
                        selectedIndex = state.activeProTab,
                        backdropLayer = backdropLayer,
                        onSelect = { idx ->
                            state.activeProTab = idx
                            if (idx == 3) state.refreshSms()
                        },
                        modifier = Modifier.fillMaxWidth()
                    )
                } else {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        LiquidGlassSurface(
                            backdropLayer = backdropLayer,
                            cornerRadius = 24.dp,
                            modifier = Modifier
                                .weight(1f)
                                .height(48.dp)
                                .clickable {
                                    LiquidGlassHaptics.selection(view)
                                    state.activeSheet = ActiveSheet.MANUAL
                                }
                        ) {
                            Row(
                                modifier = Modifier.fillMaxSize(),
                                horizontalArrangement = Arrangement.Center,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Icon(Icons.Rounded.MenuBook, null, modifier = Modifier.size(17.dp))
                                Spacer(Modifier.width(6.dp))
                                Text("随身说明书", fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold)
                            }
                        }

                        LiquidGlassSurface(
                            backdropLayer = backdropLayer,
                            cornerRadius = 24.dp,
                            tintOverlay = MaterialTheme.colorScheme.primary.copy(alpha = 0.86f),
                            modifier = Modifier
                                .weight(1f)
                                .height(48.dp)
                                .clickable {
                                    LiquidGlassHaptics.selection(view)
                                    state.activeSheet = ActiveSheet.SMART_IMPORT
                                }
                        ) {
                            Row(
                                modifier = Modifier.fillMaxSize(),
                                horizontalArrangement = Arrangement.Center,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Icon(Icons.Rounded.DownloadForOffline, null, tint = Color.White, modifier = Modifier.size(17.dp))
                                Spacer(Modifier.width(6.dp))
                                Text("导入代理网络配置", fontSize = 13.sp, fontWeight = FontWeight.Bold, color = Color.White, maxLines = 1)
                            }
                        }
                    }
                }
            }

            // 4. Floating Glass Toast
            AnimatedVisibility(
                visible = state.toastText != null,
                enter = slideInVertically { -it } + fadeIn(),
                exit = slideOutVertically { -it } + fadeOut(),
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .statusBarsPadding()
                    .padding(top = 60.dp, start = 20.dp, end = 20.dp)
            ) {
                state.toastText?.let { msg ->
                    LiquidGlassSurface(
                        backdropLayer = backdropLayer,
                        cornerRadius = 22.dp,
                        tintOverlay = if (state.toastError) Color.Red.copy(alpha = 0.22f) else null
                    ) {
                        Row(
                            modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Icon(
                                if (state.toastError) Icons.Rounded.Error else Icons.Rounded.CheckCircle,
                                contentDescription = null,
                                tint = if (state.toastError) Color(0xFFEF4444) else Color(0xFF22C55E),
                                modifier = Modifier.size(16.dp)
                            )
                            Text(msg, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, maxLines = 2)
                        }
                    }
                }
            }
        }

        // Non-interrupting Bottom Sheets
        if (state.activeSheet != ActiveSheet.NONE) {
            ModalBottomSheet(
                onDismissRequest = { state.activeSheet = ActiveSheet.NONE },
                shape = SquircleShape(28.dp)
            ) {
                when (state.activeSheet) {
                    ActiveSheet.CONNECT -> ConnectSheetContent(state)
                    ActiveSheet.PROXY -> ProxySheetContent(state)
                    ActiveSheet.REPEATER -> RepeaterSheetContent(state)
                    ActiveSheet.QUICK_TOOLS -> QuickToolsSheetContent(state)
                    ActiveSheet.SMART_IMPORT -> SmartImportSheetContent(state)
                    ActiveSheet.DIAGNOSTICS -> DiagnosticsSheetContent(state)
                    ActiveSheet.ADDONS -> AddonsSheetContent(state)
                    ActiveSheet.MANUAL -> ManualSheetContent()
                    ActiveSheet.WEB_ADMIN -> WebAdminSheetContent(state)
                    ActiveSheet.NONE -> {}
                }
            }
        }
    }
}

@Composable
private fun LivingBackdrop(wifiColor: Color, netColor: Color, modifier: Modifier = Modifier) {
    val isDark = isSystemInDarkTheme()
    val inf = rememberInfiniteTransition(label = "bgDrift")
    val drift by inf.animateFloat(
        initialValue = -1f, targetValue = 1f,
        animationSpec = infiniteRepeatable(tween(7000, easing = FastOutSlowInEasing), RepeatMode.Reverse),
        label = "drift"
    )
    Box(modifier = modifier.background(MaterialTheme.colorScheme.background)) {
        Box(
            modifier = Modifier
                .size(320.dp)
                .offset(x = (-60 + drift * 24).dp, y = (-80 - drift * 20).dp)
                .blur(90.dp)
                .background(wifiColor.copy(alpha = if (isDark) 0.28f else 0.24f), CircleShape)
        )
        Box(
            modifier = Modifier
                .size(340.dp)
                .align(Alignment.TopEnd)
                .offset(x = (70 - drift * 22).dp, y = (40 + drift * 18).dp)
                .blur(95.dp)
                .background(netColor.copy(alpha = if (isDark) 0.30f else 0.24f), CircleShape)
        )
        Box(
            modifier = Modifier
                .size(280.dp)
                .align(Alignment.BottomCenter)
                .offset(x = (drift * 30).dp, y = 90.dp)
                .blur(85.dp)
                .background(MaterialTheme.colorScheme.primary.copy(alpha = if (isDark) 0.20f else 0.14f), CircleShape)
        )
    }
}

@Composable
private fun TopGlassHud(state: F50State, backdropLayer: GraphicsLayer) {
    val view = LocalView.current
    var confirmDualBoot by remember { mutableStateOf(false) }
    val dotColor = when (state.connStatus) {
        ConnStatus.CONNECTED -> Color(0xFF22C55E)
        ConnStatus.CONNECTING, ConnStatus.RECONNECTING -> Color(0xFFF59E0B)
        ConnStatus.DEMO -> Color(0xFF06B6D4)
        else -> Color(0xFFEF4444)
    }
    val badgeText = state.connectedBadgeText

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        LiquidGlassSurface(
            backdropLayer = backdropLayer,
            cornerRadius = 20.dp,
            modifier = Modifier
                .height(38.dp)
                .clickable {
                    LiquidGlassHaptics.selection(view)
                    state.activeSheet = ActiveSheet.CONNECT
                }
        ) {
            Row(
                modifier = Modifier.padding(horizontal = 11.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Box(Modifier.size(8.dp).clip(CircleShape).background(dotColor))
                Text(badgeText, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
                Icon(Icons.Rounded.KeyboardArrowDown, null, modifier = Modifier.size(15.dp))
            }
        }

        Spacer(Modifier.weight(1f))

        // 1-Tap Dual-Boot System Switcher Pill (F50 Pro only)
        if (state.snapshot.capabilities.supportsDualBoot) {
            LiquidGlassSurface(
                backdropLayer = backdropLayer,
                cornerRadius = 20.dp,
                modifier = Modifier
                    .height(38.dp)
                    .clickable {
                        LiquidGlassHaptics.selection(view)
                        confirmDualBoot = true
                    }
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 11.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp)
                ) {
                    Icon(Icons.Rounded.SwapHoriz, null, tint = Color(0xFFF59E0B), modifier = Modifier.size(15.dp))
                    Text("双系统", fontSize = 12.sp, fontWeight = FontWeight.Bold, maxLines = 1)
                }
            }
        }

        // Hero 1-Tap Simple <-> Advanced Switcher
        LiquidGlassSurface(
            backdropLayer = backdropLayer,
            cornerRadius = 20.dp,
            tintOverlay = if (state.isAdvancedMode) MaterialTheme.colorScheme.primary.copy(alpha = 0.88f) else null,
            modifier = Modifier
                .height(38.dp)
                .clickable {
                    LiquidGlassHaptics.selection(view)
                    state.toggleAdvancedMode()
                }
        ) {
            Row(
                modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp)
            ) {
                Icon(
                    if (state.isAdvancedMode) Icons.Rounded.AutoAwesome else Icons.Rounded.Tune,
                    contentDescription = null,
                    tint = if (state.isAdvancedMode) Color.White else MaterialTheme.colorScheme.onSurface,
                    modifier = Modifier.size(14.dp)
                )
                Text(
                    if (state.isAdvancedMode) "返回极简" else "高级功能",
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Bold,
                    color = if (state.isAdvancedMode) Color.White else MaterialTheme.colorScheme.onSurface,
                    maxLines = 1
                )
            }
        }
    }

    if (confirmDualBoot) {
        AlertDialog(
            onDismissRequest = { confirmDualBoot = false },
            title = { Text("切换至原厂 Android 15？") },
            text = { Text("当前运行槽 _b（OpenWrt）。确认后将重启进入槽 _a 原厂安卓系统；长按机身右侧红键 5 秒可随时切回 OpenWrt。") },
            confirmButton = { TextButton(onClick = { confirmDualBoot = false; state.switchToAndroid() }) { Text("一键切换并重启") } },
            dismissButton = { TextButton(onClick = { confirmDualBoot = false }) { Text("取消") } }
        )
    }
}

// ============================================================================
// Photorealistic ZTE F50 Pro Hardware Digital Twin (Real Side Layout)
// ============================================================================

@Composable
fun F50DeviceTwin(
    wifiLed: LedColor,
    netLed: LedColor,
    wifiEffect: LedEffect = LedEffect.SOLID,
    netEffect: LedEffect = LedEffect.SOLID,
    compact: Boolean = false,
    onTapRedButton: () -> Unit
) {
    val size = if (compact) 128.dp else 160.dp
    val view = LocalView.current
    val needsBlink = (wifiLed != LedColor.OFF && wifiEffect != LedEffect.SOLID) ||
        (netLed != LedColor.OFF && netEffect != LedEffect.SOLID)
    var blinkTick by remember { mutableIntStateOf(0) }
    LaunchedEffect(needsBlink) {
        if (!needsBlink) {
            blinkTick = 0
        } else {
            while (true) {
                kotlinx.coroutines.delay(250)
                blinkTick += 1
            }
        }
    }
    val wifiTint = if (wifiLed != LedColor.OFF && wifiEffect.isLitAtTick(blinkTick)) wifiLed.composeColor else LedColor.OFF.composeColor
    val netTint = if (netLed != LedColor.OFF && netEffect.isLitAtTick(blinkTick)) netLed.composeColor else LedColor.OFF.composeColor

    Box(modifier = Modifier.size(size + 22.dp), contentAlignment = Alignment.Center) {
        // Top RESET pinhole
        Box(
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(x = size * 0.20f, y = 7.dp)
                .size(width = 10.dp, height = 3.dp)
                .clip(CircleShape)
                .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.35f))
        )

        // Left SIM tray
        Box(
            modifier = Modifier
                .align(Alignment.CenterStart)
                .offset(x = 6.dp, y = size * 0.12f)
                .size(width = 4.dp, height = size * 0.24f)
                .border(1.2.dp, MaterialTheme.colorScheme.onSurface.copy(alpha = 0.4f), RoundedCornerShape(2.dp))
        )

        // Right Iconic RED Physical Function Button
        Box(
            modifier = Modifier
                .align(Alignment.CenterEnd)
                .offset(x = (-5).dp, y = (-size * 0.02f))
                .size(width = 8.dp, height = size * 0.21f)
                .clip(RoundedCornerShape(4.dp))
                .background(Color(0xFFDC2626))
                .clickable {
                    LiquidGlassHaptics.lightImpact(view)
                    onTapRedButton()
                }
        )

        // Bottom USB-C Port
        Box(
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .offset(y = (-4).dp)
                .size(width = size * 0.22f, height = 8.dp)
                .clip(RoundedCornerShape(3.dp))
                .background(Color(0xFF27272A))
        )

        // Fluted Matte White Shell
        Box(
            modifier = Modifier
                .size(size)
                .shadow(16.dp, SquircleShape(if (compact) 20.dp else 24.dp))
                .clip(SquircleShape(if (compact) 20.dp else 24.dp))
                .background(Brush.linearGradient(listOf(Color(0xFFFDFDFB), Color(0xFFECEBE5))))
                .border(1.dp, Color.Black.copy(alpha = 0.14f), SquircleShape(if (compact) 20.dp else 24.dp))
        ) {
            // Horizontal fluted grooves
            Column(
                modifier = Modifier.fillMaxSize().padding(top = if (compact) 40.dp else 50.dp),
                verticalArrangement = Arrangement.spacedBy(if (compact) 6.dp else 8.dp)
            ) {
                repeat(8) {
                    Box(modifier = Modifier.fillMaxWidth().height(if (compact) 3.dp else 4.dp).background(Color.Black.copy(alpha = 0.045f)))
                }
            }

            // Iconic Piano-Black Top Visor
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 7.dp, vertical = 7.dp)
                    .height(if (compact) 30.dp else 36.dp)
                    .clip(RoundedCornerShape(if (compact) 10.dp else 12.dp))
                    .background(Color(0xFF111215))
                    .padding(horizontal = 10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(Icons.Rounded.Wifi, null, tint = wifiTint, modifier = Modifier.size(if (compact) 14.dp else 17.dp))
                Spacer(Modifier.width(8.dp))
                Icon(Icons.Rounded.SignalCellularAlt, null, tint = netTint, modifier = Modifier.size(if (compact) 14.dp else 17.dp))
                Spacer(Modifier.weight(1f))
                Box(
                    modifier = Modifier
                        .size(width = if (compact) 24.dp else 28.dp, height = if (compact) 20.dp else 23.dp)
                        .clip(RoundedCornerShape(6.dp))
                        .background(Color(0xFFDC2626)),
                    contentAlignment = Alignment.Center
                ) {
                    Text("5G+", fontSize = if (compact) 8.5.sp else 10.sp, fontWeight = FontWeight.Black, color = Color(0xFF111215))
                }
            }

            // Centered Square N (NFC) Mark
            Box(
                modifier = Modifier
                    .align(Alignment.Center)
                    .offset(y = size * 0.14f)
                    .size(if (compact) 20.dp else 24.dp)
                    .clip(RoundedCornerShape(5.dp))
                    .background(Color(0xFF737373)),
                contentAlignment = Alignment.Center
            ) {
                Text("N", fontSize = if (compact) 11.sp else 13.sp, fontWeight = FontWeight.Bold, color = Color.White)
            }
        }
    }
}

// ============================================================================
// DEFAULT: 极简老板模式 (Simple / Boss Mode)
// ============================================================================

@Composable
private fun SimpleBossScreen(state: F50State, backdropLayer: GraphicsLayer) {
    val activeNode = state.proxyGroups.firstOrNull { it.name == state.selectedGroup }?.now
        ?: state.proxyGroups.firstOrNull()?.now ?: "点此选节点"

    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 16.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        Spacer(Modifier.height(4.dp))

        val liveOrDemo = state.isLiveOrDemo
        if (state.snapshot.deviceProfile == DeviceProfile.F50_PRO) {
            F50DeviceTwin(
                wifiLed = if (liveOrDemo) state.snapshot.wifiLed else LedColor.OFF,
                netLed = if (liveOrDemo) state.snapshot.netLed else LedColor.OFF,
                wifiEffect = if (liveOrDemo) state.snapshot.wifiLedEffect else LedEffect.SOLID,
                netEffect = if (liveOrDemo) state.snapshot.netLedEffect else LedEffect.SOLID,
                onTapRedButton = { state.toggleOpenClash() }
            )
        } else {
            val accent = if (liveOrDemo && state.snapshot.openClashRunning) Color(0xFFA855F7) else Color(0xFF06B6D4)
            LiquidGlassSurface(
                backdropLayer = backdropLayer,
                cornerRadius = 24.dp,
                tintOverlay = accent.copy(alpha = 0.12f),
                modifier = Modifier.fillMaxWidth()
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    Box(
                        modifier = Modifier.size(56.dp).clip(CircleShape).background(accent.copy(alpha = 0.2f)),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            if (state.snapshot.deviceProfile == DeviceProfile.ZTE_MU300) Icons.Rounded.CellTower else Icons.Rounded.Router,
                            null,
                            tint = accent,
                            modifier = Modifier.size(28.dp)
                        )
                    }
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text("${state.snapshot.model} · ${state.snapshot.deviceProfile.shortName}", fontSize = 14.5.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text("管理地址 ${state.routerHost} · 仅启用当前机型支持模块，绝不盲改未知固件", fontSize = 11.5.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 2)
                    }
                }
            }
        }

        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            val headline = when (state.connStatus) {
                ConnStatus.CONNECTED, ConnStatus.DEMO -> state.snapshot.statusHeadline
                ConnStatus.RECONNECTING -> "设备已断开 · 正在等待重连"
                ConnStatus.CONNECTING -> "正在探测路由器能力..."
                else -> "未连上路由器"
            }
            Text(headline, fontSize = 17.sp, fontWeight = FontWeight.Bold)
            if (liveOrDemo) {
                if (state.snapshot.capabilities.supportsF50ProKeys) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Box(Modifier.size(8.dp).clip(CircleShape).background(state.snapshot.wifiLed.composeColor))
                        Text("Wi-Fi ${state.snapshot.wifiLed.labelWith(state.snapshot.wifiLedEffect)}", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Text("·", color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Box(Modifier.size(8.dp).clip(CircleShape).background(state.snapshot.netLed.composeColor))
                        Text("信号 ${state.snapshot.netLed.labelWith(state.snapshot.netLedEffect)}", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                } else {
                    Text("${state.snapshot.deviceProfile.shortName} · ${state.snapshot.openwrtRelease} · 优雅降级兼容", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            } else {
                Text(
                    if (state.connStatus == ConnStatus.RECONNECTING) "拔电或重启开机约 25 秒（先白灯→闪灯→就绪），恢复后自动同步"
                    else "请确认手机已连上路由器热点（支持 F50 Pro 与通用 OpenWrt）",
                    fontSize = 12.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    textAlign = TextAlign.Center
                )
            }
        }

        // 3-Metric Strip (Adapts to Cellular vs Generic OpenWrt)
        LiquidGlassSurface(backdropLayer = backdropLayer, cornerRadius = 20.dp, modifier = Modifier.fillMaxWidth()) {
            Row(modifier = Modifier.fillMaxWidth().padding(vertical = 12.dp), horizontalArrangement = Arrangement.SpaceEvenly) {
                if (state.snapshot.capabilities.supportsMu300Dash) {
                    MetricCol("实时下行", if (liveOrDemo) DeviceSnapshot.formatSpeed(state.snapshot.downBps) else "—")
                    MetricCol("5G 信号", if (liveOrDemo && state.snapshot.cellularOnline) "${state.snapshot.rsrp.toInt()} dBm" else "离线")
                    MetricCol("已连设备", if (liveOrDemo) "${state.snapshot.clientCount} 台" else "—")
                } else {
                    MetricCol("代理内核", if (liveOrDemo) (if (state.snapshot.openClashRunning) state.snapshot.mihomoVersion else "已停用") else "—")
                    MetricCol("可用内存", if (liveOrDemo) "${state.snapshot.memAvailMb} MB" else "—")
                    MetricCol("已运行", if (liveOrDemo) DeviceSnapshot.formatUptime(state.snapshot.uptimeSeconds) else "—")
                }
            }
        }

        // Reconnecting / First-time Disconnected Action Strip
        if (state.connStatus == ConnStatus.RECONNECTING) {
            LiquidGlassSurface(
                backdropLayer = backdropLayer,
                cornerRadius = 20.dp,
                tintOverlay = Color(0xFFF59E0B).copy(alpha = 0.16f),
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable { state.retryReconnectNow() }
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    Box(
                        modifier = Modifier.size(38.dp).clip(RoundedCornerShape(12.dp)).background(Color(0xFFF59E0B)),
                        contentAlignment = Alignment.Center
                    ) {
                        CircularProgressIndicator(color = Color.White, strokeWidth = 2.dp, modifier = Modifier.size(18.dp))
                    }
                    Column(Modifier.weight(1f)) {
                        Text("已与 F50 Pro 断开 · 正在自动重连", fontSize = 13.5.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text("重新插电开机约 25 秒，连回热点后自动恢复（点此立即重试）", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 2)
                    }
                    Icon(Icons.Rounded.Refresh, null, tint = Color(0xFFF59E0B))
                }
            }
        } else if (state.connStatus != ConnStatus.CONNECTED && state.connStatus != ConnStatus.CONNECTING) {
            LiquidGlassSurface(
                backdropLayer = backdropLayer,
                cornerRadius = 20.dp,
                tintOverlay = MaterialTheme.colorScheme.primary.copy(alpha = 0.14f),
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable {
                        state.activeSheet = ActiveSheet.CONNECT
                    }
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    Box(
                        modifier = Modifier
                            .size(38.dp)
                            .clip(RoundedCornerShape(12.dp))
                            .background(MaterialTheme.colorScheme.primary),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(Icons.Rounded.QrCodeScanner, null, tint = Color.White, modifier = Modifier.size(21.dp))
                    }
                    Column(Modifier.weight(1f)) {
                        Text(
                            if (state.connStatus == ConnStatus.DEMO) "当前为离线演示 · 点此扫码直连真机" else "尚未连上 F50 Pro · 扫码免输密码",
                            fontSize = 13.5.sp,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        Text(
                            "支持相机扫码、相册选整张交付卡片，免输复杂 root 密码",
                            fontSize = 11.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    Icon(Icons.Rounded.ChevronRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }

        // Control Center 2x2 Glass Grid
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            GlassControlTile(
                backdropLayer = backdropLayer,
                icon = Icons.Rounded.Shield,
                tint = Color(0xFFA855F7),
                title = "一键代理",
                subtitle = if (liveOrDemo) (if (state.snapshot.openClashRunning) "已开启" else "已关闭") else "等待重连",
                isOn = liveOrDemo && state.snapshot.openClashRunning,
                onClick = { state.toggleOpenClash() },
                modifier = Modifier.weight(1f)
            )
            GlassControlTile(
                backdropLayer = backdropLayer,
                icon = Icons.Rounded.Public,
                tint = Color(0xFF3B82F6),
                title = "地区节点",
                subtitle = state.activeNodeLiveSubtitle,
                isOn = false,
                onClick = { state.activeSheet = ActiveSheet.PROXY },
                modifier = Modifier.weight(1f)
            )
        }

        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            if (state.snapshot.capabilities.supportsRepeater) {
                GlassControlTile(
                    backdropLayer = backdropLayer,
                    icon = Icons.Rounded.Wifi,
                    tint = Color(0xFF06B6D4),
                    title = "Wi-Fi 中继",
                    subtitle = if (state.snapshot.repeaterConnected) state.snapshot.repeaterSsid else "酒店 / 公司省流",
                    isOn = state.snapshot.repeaterConnected,
                    onClick = { state.activeSheet = ActiveSheet.REPEATER; state.scanWifi() },
                    modifier = Modifier.weight(1f)
                )
            } else {
                GlassControlTile(
                    backdropLayer = backdropLayer,
                    icon = Icons.Rounded.HealthAndSafety,
                    tint = Color(0xFF22C55E),
                    title = "网络只读体检",
                    subtitle = if (state.snapshot.networkAudit.available) {
                        if (state.snapshot.networkAudit.issueCount == 0) "5 项全优" else "${state.snapshot.networkAudit.issueCount} 项可优化"
                    } else "查 IPv6 / 提速",
                    isOn = false,
                    onClick = { state.activeSheet = ActiveSheet.DIAGNOSTICS; state.runDiagnostics() },
                    modifier = Modifier.weight(1f)
                )
            }
            GlassControlTile(
                backdropLayer = backdropLayer,
                icon = Icons.Rounded.QrCode2,
                tint = Color(0xFFF59E0B),
                title = "热点分享",
                subtitle = "亮码连 Wi-Fi",
                isOn = false,
                onClick = { state.activeSheet = ActiveSheet.QUICK_TOOLS },
                modifier = Modifier.weight(1f)
            )
        }

        // Staged Config Banner (Offline staging ready!)
        state.stagedConfig?.let { staged ->
            LiquidGlassSurface(
                backdropLayer = backdropLayer,
                cornerRadius = 18.dp,
                tintOverlay = MaterialTheme.colorScheme.primary.copy(alpha = 0.16f),
                modifier = Modifier.fillMaxWidth()
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Icon(Icons.Rounded.CloudUpload, null, tint = MaterialTheme.colorScheme.primary)
                    Column(Modifier.weight(1f)) {
                        Text("暂存配置待推送：${staged.name}", fontSize = 12.5.sp, fontWeight = FontWeight.Bold, maxLines = 1)
                        Text(staged.summary, fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
                    }
                    Button(onClick = { state.pushStagedNow() }, contentPadding = PaddingValues(horizontal = 12.dp, vertical = 4.dp)) {
                        Text("推送", fontSize = 12.sp)
                    }
                }
            }
        }

        // One-Tap Auto-Login Web Admin Console Card
        LiquidGlassSurface(
            backdropLayer = backdropLayer,
            cornerRadius = 18.dp,
            modifier = Modifier
                .fillMaxWidth()
                .clickable { state.openWebAdmin(0) }
        ) {
            Row(
                modifier = Modifier.fillMaxWidth().padding(13.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Box(Modifier.size(34.dp).clip(CircleShape).background(Color(0xFF3B82F6).copy(alpha = 0.16f)), contentAlignment = Alignment.Center) {
                    Icon(Icons.Rounded.Language, null, tint = Color(0xFF3B82F6), modifier = Modifier.size(18.dp))
                }
                Column(Modifier.weight(1f)) {
                    Text("一键进入网页端后台管理", fontSize = 13.sp, fontWeight = FontWeight.Bold)
                    Text("${state.routerHost} · 免输密码直进 OpenWrt 与 OpenClash 面板", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                Icon(Icons.Rounded.ChevronRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }

        // One-Tap Diagnostics & Quota Card
        LiquidGlassSurface(
            backdropLayer = backdropLayer,
            cornerRadius = 18.dp,
            modifier = Modifier
                .fillMaxWidth()
                .clickable {
                    state.activeSheet = ActiveSheet.DIAGNOSTICS
                    state.runDiagnostics()
                }
        ) {
            Row(
                modifier = Modifier.fillMaxWidth().padding(13.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                val warnColor = when (state.quotaWarnLevel) {
                    2 -> Color(0xFFEF4444); 1 -> Color(0xFFF59E0B); else -> Color(0xFF22C55E)
                }
                Box(Modifier.size(34.dp).clip(CircleShape).background(warnColor.copy(alpha = 0.16f)), contentAlignment = Alignment.Center) {
                    Icon(Icons.Rounded.HealthAndSafety, null, tint = warnColor, modifier = Modifier.size(18.dp))
                }
                Column(Modifier.weight(1f)) {
                    Text(
                        if (state.quotaWarnLevel >= 1) "本月流量预警 · 点此一键网络体检" else "遇到连不上网？点此一键体检自愈",
                        fontSize = 12.5.sp, fontWeight = FontWeight.Bold
                    )
                    Text(
                        "本月已用 ${DeviceSnapshot.formatBytes(state.snapshot.monthUsedBytes)} / ${state.monthlyQuotaGb.toInt()} GB · 自动排查 5G 与节点",
                        fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1
                    )
                }
                Icon(Icons.Rounded.ChevronRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }

        Spacer(Modifier.height(92.dp))
    }
}

@Composable
private fun MetricCol(label: String, value: String) {
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Text(value, fontSize = 14.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
        Text(label, fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

// ============================================================================
// PRO MODE: 5-Tab Workspace (总览 / 代理 / 网络 / 短信 / 系统)
// ============================================================================

@Composable
private fun ProWorkspace(state: F50State, backdropLayer: GraphicsLayer) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        when (state.activeProTab) {
            0 -> ProOverviewContent(state, backdropLayer)
            1 -> ProProxyContent(state, backdropLayer)
            2 -> ProNetworkContent(state, backdropLayer)
            3 -> ProSmsContent(state, backdropLayer)
            4 -> ProSystemContent(state, backdropLayer)
        }
        Spacer(Modifier.height(96.dp))
    }
}

@Composable
private fun ProOverviewContent(state: F50State, backdropLayer: GraphicsLayer) {
    LiquidGlassSurface(backdropLayer, cornerRadius = 22.dp, modifier = Modifier.fillMaxWidth()) {
        Row(modifier = Modifier.padding(14.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            val liveOrDemo = state.isLiveOrDemo
            F50DeviceTwin(
                wifiLed = if (liveOrDemo) state.snapshot.wifiLed else LedColor.OFF,
                netLed = if (liveOrDemo) state.snapshot.netLed else LedColor.OFF,
                wifiEffect = if (liveOrDemo) state.snapshot.wifiLedEffect else LedEffect.SOLID,
                netEffect = if (liveOrDemo) state.snapshot.netLedEffect else LedEffect.SOLID,
                compact = true
            ) { state.toggleOpenClash() }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text("${state.snapshot.networkType} · ${state.snapshot.operatorName}", fontSize = 16.sp, fontWeight = FontWeight.Bold)
                Text(state.snapshot.matchedLedName, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Text("下行 ${DeviceSnapshot.formatSpeed(state.snapshot.downBps)}  上行 ${DeviceSnapshot.formatSpeed(state.snapshot.upBps)}", fontSize = 12.sp, fontFamily = FontFamily.Monospace)
                Text("频段 ${state.snapshot.band} · ${state.snapshot.bandwidthMhz}MHz · RSRP ${state.snapshot.rsrp} · SINR ${state.snapshot.sinr}", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }

    LiquidGlassSurface(backdropLayer, cornerRadius = 22.dp, modifier = Modifier.fillMaxWidth()) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("温度、存储与月流量限额（${state.monthlyQuotaGb.toInt()} GB）", fontSize = 13.5.sp, fontWeight = FontWeight.Bold)
            Text("SoC ${state.snapshot.socTempC}℃ / 基带 ${state.snapshot.modemTempC}℃ · 存储 ${state.snapshot.storageUsedMb}/${state.snapshot.storageTotalMb} MB", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text("今日 ${DeviceSnapshot.formatBytes(state.snapshot.todayUsedBytes)} · 本月 ${DeviceSnapshot.formatBytes(state.snapshot.monthUsedBytes)}", fontSize = 12.sp)
            LinearProgressIndicator(
                progress = { state.quotaFraction.coerceIn(0f, 1f) },
                modifier = Modifier.fillMaxWidth().height(6.dp).clip(CircleShape)
            )
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(30.0, 50.0, 100.0, 200.0, 500.0).forEach { cap ->
                    FilterChip(
                        selected = state.monthlyQuotaGb.toInt() == cap.toInt(),
                        onClick = { state.updateQuota(cap) },
                        label = { Text("${cap.toInt()}G", fontSize = 11.sp) }
                    )
                }
            }
        }
    }

    LiquidGlassSurface(backdropLayer, cornerRadius = 22.dp, modifier = Modifier.fillMaxWidth()) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("实机双灯规则与 4 秒点亮预览", fontSize = 13.5.sp, fontWeight = FontWeight.Bold)
            state.snapshot.ledRules.forEach { rule ->
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.05f))
                        .clickable { state.previewLed(rule) }
                        .padding(horizontal = 12.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Box(Modifier.size(10.dp).clip(CircleShape).background(rule.wifiColor.composeColor))
                    Spacer(Modifier.width(5.dp))
                    Box(Modifier.size(10.dp).clip(CircleShape).background(rule.netColor.composeColor))
                    Spacer(Modifier.width(10.dp))
                    Text(rule.name, fontSize = 13.sp, modifier = Modifier.weight(1f), fontWeight = if (rule.isMatched) FontWeight.Bold else FontWeight.Normal)
                    Text(if (rule.isMatched) "生效中" else "预览", fontSize = 11.sp, color = MaterialTheme.colorScheme.primary)
                }
            }
        }
    }
}

@Composable
private fun ProProxyContent(state: F50State, backdropLayer: GraphicsLayer) {
    LiquidGlassSurface(backdropLayer, cornerRadius = 22.dp, modifier = Modifier.fillMaxWidth()) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text("OpenClash · ${state.snapshot.mihomoVersion}", fontSize = 15.sp, fontWeight = FontWeight.Bold)
                    Text(if (state.snapshot.openClashRunning) "运行中 · 局域网全自动代理" else "已停止 · 原生直连", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Button(onClick = { state.toggleOpenClash() }) { Text(if (state.snapshot.openClashRunning) "关闭" else "开启") }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                ProxyMode.entries.forEach { mode ->
                    FilterChip(
                        selected = state.snapshot.proxyMode == mode,
                        onClick = { state.setProxyMode(mode) },
                        label = { Text(mode.title, fontSize = 12.sp) }
                    )
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(onClick = { state.activeSheet = ActiveSheet.SMART_IMPORT }, modifier = Modifier.weight(1f)) {
                    Text("导入代理网络配置")
                }
                OutlinedButton(onClick = { state.testGroupDelay() }, enabled = !state.isTestingDelay) {
                    Text(if (state.isTestingDelay) "测速中" else "一键测速")
                }
            }
        }
    }

    val group = state.proxyGroups.firstOrNull { it.name == state.selectedGroup } ?: state.proxyGroups.firstOrNull()
    if (group != null) {
        val cleanNodes = group.all.filter { !state.isInfoBannerNode(it) }
        LiquidGlassSurface(backdropLayer, cornerRadius = 22.dp, modifier = Modifier.fillMaxWidth()) {
            Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                state.subscriptionQuota?.let { SubscriptionQuotaBar(it) }
                SiteSpeedTestPanel(state = state)

                Row(modifier = Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    state.proxyGroups.forEach { g ->
                        FilterChip(selected = g.name == group.name, onClick = { state.selectedGroup = g.name }, label = { Text(g.name, fontSize = 12.sp) })
                    }
                }
                cleanNodes.forEach { nodeName ->
                    val node = state.proxyNodes[nodeName]
                    val active = group.now == nodeName
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .background(if (active) MaterialTheme.colorScheme.primary.copy(alpha = 0.16f) else MaterialTheme.colorScheme.onSurface.copy(alpha = 0.04f))
                            .clickable { state.selectNode(group.name, nodeName) }
                            .padding(horizontal = 12.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(nodeName, fontSize = 13.sp, fontWeight = if (active) FontWeight.Bold else FontWeight.Medium, modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(node?.delayText ?: "—", fontSize = 12.sp, fontWeight = FontWeight.Bold, color = node?.delayColor ?: Color.Gray, fontFamily = FontFamily.Monospace)
                    }
                }
            }
        }
    }
}

@Composable
private fun ProNetworkContent(state: F50State, backdropLayer: GraphicsLayer) {
    // 4-Way SIM Slot Matrix
    LiquidGlassSurface(backdropLayer, cornerRadius = 22.dp, modifier = Modifier.fillMaxWidth()) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text("4 路 SIM 卡槽矩阵", fontSize = 14.5.sp, fontWeight = FontWeight.Bold)
                    Text("双基带 A/B 通道互斥 · 当前卡 ${state.snapshot.activeCard}", fontSize = 11.5.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                OutlinedButton(onClick = { state.probeSims() }) { Text("检测有效卡", fontSize = 12.sp) }
            }
            state.snapshot.simCards.chunked(2).forEach { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    row.forEach { card ->
                        Column(
                            modifier = Modifier
                                .weight(1f)
                                .clip(RoundedCornerShape(14.dp))
                                .background(if (card.isActive) Color(0xFF22C55E).copy(alpha = 0.14f) else MaterialTheme.colorScheme.onSurface.copy(alpha = 0.05f))
                                .clickable { if (!card.isActive) state.switchSim(card) }
                                .padding(10.dp)
                        ) {
                            Text("${card.label} · 通道${card.channel}", fontSize = 12.5.sp, fontWeight = FontWeight.Bold)
                            Text(card.operatorName, fontSize = 11.5.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            Text(if (card.isActive) "使用中 · 主卡" else "点击启用", fontSize = 11.sp, color = if (card.isActive) Color(0xFF22C55E) else MaterialTheme.colorScheme.primary)
                        }
                    }
                }
            }
        }
    }

    // Route Mode Priority
    LiquidGlassSurface(backdropLayer, cornerRadius = 22.dp, modifier = Modifier.fillMaxWidth()) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("上网出口优先级（无极热切）", fontSize = 14.sp, fontWeight = FontWeight.Bold)
            RouteMode.entries.chunked(2).forEach { pair ->
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    pair.forEach { mode ->
                        val active = state.snapshot.routeMode == mode
                        Column(
                            modifier = Modifier
                                .weight(1f)
                                .clip(RoundedCornerShape(14.dp))
                                .background(if (active) MaterialTheme.colorScheme.primary.copy(alpha = 0.16f) else MaterialTheme.colorScheme.onSurface.copy(alpha = 0.05f))
                                .clickable { state.setRouteMode(mode) }
                                .padding(10.dp)
                        ) {
                            Text(mode.title, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                            Text(mode.subtitle, fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
            }
            Button(onClick = { state.activeSheet = ActiveSheet.REPEATER; state.scanWifi() }, modifier = Modifier.fillMaxWidth()) {
                Text("扫描并连接酒店 / 公司 Wi-Fi 中继")
            }
        }
    }
}

@Composable
private fun ProSmsContent(state: F50State, backdropLayer: GraphicsLayer) {
    val ctx = LocalContext.current
    var toNum by remember { mutableStateOf("") }
    var body by remember { mutableStateOf("") }

    LiquidGlassSurface(backdropLayer, cornerRadius = 22.dp, modifier = Modifier.fillMaxWidth()) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("5G 卡槽短信验证码中心", fontSize = 14.5.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                OutlinedButton(onClick = { state.refreshSms() }) { Text("刷新") }
            }
            OutlinedTextField(value = toNum, onValueChange = { toNum = it }, label = { Text("发送号码（如 10010）") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
            OutlinedTextField(value = body, onValueChange = { body = it }, label = { Text("短信内容（如 CXLL）") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
            Button(onClick = { state.sendSms(toNum, body); toNum = ""; body = "" }, enabled = toNum.isNotBlank() && body.isNotBlank(), modifier = Modifier.fillMaxWidth()) {
                Text("发送短信")
            }
        }
    }

    state.smsList.forEach { msg ->
        LiquidGlassSurface(backdropLayer, cornerRadius = 18.dp, modifier = Modifier.fillMaxWidth()) {
            Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row {
                    Text(msg.sender, fontWeight = FontWeight.Bold, fontSize = 14.sp, modifier = Modifier.weight(1f))
                    Text(msg.dateText, fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Text(msg.body, fontSize = 13.sp)
                msg.verificationCode?.let { code ->
                    Button(onClick = {
                        val cm = ctx.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                        cm.setPrimaryClip(ClipData.newPlainText("OTP", code))
                        state.showToast("验证码 $code 已复制")
                    }) { Text("一键复制验证码 $code") }
                }
            }
        }
    }
}

@Composable
private fun ProSystemContent(state: F50State, backdropLayer: GraphicsLayer) {
    var confirmAndroid by remember { mutableStateOf(false) }

    LiquidGlassSurface(backdropLayer, cornerRadius = 22.dp, modifier = Modifier.fillMaxWidth()) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text("A / B 双系统热切换（当前 _b OpenWrt）", fontSize = 14.5.sp, fontWeight = FontWeight.Bold)
            Button(onClick = { confirmAndroid = true }, modifier = Modifier.fillMaxWidth()) {
                Text("一键重启切换至原厂 Android 15（槽 _a）")
            }
            Text("切至安卓后连背面原厂 Wi-Fi 访问 192.168.0.1:2333；任意系统长按右侧红键 5 秒均可双向互切。", fontSize = 11.5.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }

    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        GlassControlTile(backdropLayer, Icons.Rounded.Language, Color(0xFF3B82F6), "OpenWrt 后台", "${state.routerHost} 免密直进", false, { state.openWebAdmin(0) }, Modifier.weight(1f))
        GlassControlTile(backdropLayer, Icons.Rounded.Dashboard, Color(0xFF10B981), "OpenClash 面板", ":${state.snapshot.mihomoPort} 网页控制台", false, { state.openWebAdmin(1) }, Modifier.weight(1f))
    }
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        GlassControlTile(backdropLayer, Icons.Rounded.HealthAndSafety, Color(0xFF22C55E), "一键网络体检", "排查与自愈", false, { state.activeSheet = ActiveSheet.DIAGNOSTICS; state.runDiagnostics() }, Modifier.weight(1f))
        GlassControlTile(backdropLayer, Icons.Rounded.Extension, Color(0xFFA855F7), "扩展与固件", "热拔插 · 更新", false, { state.activeSheet = ActiveSheet.ADDONS; state.refreshAddonsAndFw() }, Modifier.weight(1f))
    }
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        GlassControlTile(backdropLayer, Icons.Rounded.RestartAlt, Color(0xFFF59E0B), "重启路由器", "约 25 秒恢复", false, { state.rebootRouter() }, Modifier.weight(1f))
        GlassControlTile(backdropLayer, Icons.Rounded.MenuBook, Color(0xFF3B82F6), "随身说明书", "外观·灯色对照", false, { state.activeSheet = ActiveSheet.MANUAL }, Modifier.weight(1f))
    }

    if (confirmAndroid) {
        AlertDialog(
            onDismissRequest = { confirmAndroid = false },
            title = { Text("切换至原厂 Android 15？") },
            text = { Text("设备将重启进入槽 _a 原厂安卓系统。长按机身右侧红键 5 秒可随时切回 OpenWrt。") },
            confirmButton = { TextButton(onClick = { confirmAndroid = false; state.switchToAndroid() }) { Text("确认切换") } },
            dismissButton = { TextButton(onClick = { confirmAndroid = false }) { Text("取消") } }
        )
    }
}

// ============================================================================
// Modal Bottom Sheets
// ============================================================================

@Composable
private fun ConnectSheetContent(state: F50State) {
    val ctx = LocalContext.current
    val view = LocalView.current
    val scope = rememberCoroutineScope()
    var host by remember { mutableStateOf(state.routerHost) }
    var pw by remember { mutableStateOf(state.routerPassword) }
    var scanError by remember { mutableStateOf<String?>(null) }
    var showMyQr by remember { mutableStateOf(false) }

    fun handlePairingCode(raw: String) {
        val parsed = F50State.parsePairingPayload(raw)
        if (parsed != null) {
            scanError = null
            host = parsed.host
            pw = parsed.password
            LiquidGlassHaptics.success(view)
            state.saveAndConnect(parsed.host, parsed.password)
            state.activeSheet = ActiveSheet.NONE
        } else {
            scanError = "该二维码不是 F50 Pro 配对码（请扫交付卡片右下角「App 扫码直连」码）"
        }
    }

    val qrScanner = rememberLauncherForActivityResult(ScanContract()) { result ->
        val contents = result.contents
        if (!contents.isNullOrBlank()) {
            handlePairingCode(contents)
        }
    }

    val photoPicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) {
            scope.launch {
                val codes = withContext(Dispatchers.IO) { QrHelper.decodeQrFromUri(ctx, uri) }
                val pairing = codes.firstOrNull { F50State.parsePairingPayload(it) != null }
                if (pairing != null) {
                    handlePairingCode(pairing)
                } else {
                    scanError = "图片中未找到 F50 Pro 配对二维码（支持直接选整张老板交付卡片）"
                }
            }
        }
    }

    Column(
        Modifier
            .padding(20.dp)
            .verticalScroll(rememberScrollState())
            .navigationBarsPadding(),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Text("连接 F50 Pro", fontSize = 18.sp, fontWeight = FontWeight.Bold)

        // Hero 1-Tap QR Scan & Album Photo-QR Strip (Zero manual password typing!)
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxWidth()) {
            Button(
                onClick = {
                    LiquidGlassHaptics.selection(view)
                    scanError = null
                    val opts = ScanOptions().apply {
                        setDesiredBarcodeFormats(ScanOptions.QR_CODE)
                        setPrompt("对准 F50 Pro 交付卡片或另一台手机的「App 配对二维码」")
                        setBeepEnabled(false)
                        setOrientationLocked(false)
                    }
                    qrScanner.launch(opts)
                },
                modifier = Modifier.weight(1f)
            ) {
                Icon(Icons.Rounded.QrCodeScanner, null, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(6.dp))
                Text("扫码一键直连", fontWeight = FontWeight.Bold)
            }

            OutlinedButton(
                onClick = {
                    LiquidGlassHaptics.selection(view)
                    scanError = null
                    photoPicker.launch("image/*")
                },
                modifier = Modifier.weight(1f)
            ) {
                Icon(Icons.Rounded.PhotoLibrary, null, modifier = Modifier.size(17.dp))
                Spacer(Modifier.width(6.dp))
                Text("相册选配对码")
            }
        }

        scanError?.let { Text(it, color = Color(0xFFF59E0B), fontSize = 12.sp) }

        OutlinedTextField(value = host, onValueChange = { host = it }, label = { Text("路由器地址（支持 F50 Pro 与通用 OpenWrt）") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
            listOf("192.168.77.1", "192.168.1.1", "192.168.8.1").forEach { preset ->
                FilterChip(
                    selected = host == preset,
                    onClick = { host = preset; LiquidGlassHaptics.selection(view) },
                    label = { Text(preset, fontSize = 11.sp, fontFamily = FontFamily.Monospace) }
                )
            }
        }
        OutlinedTextField(value = pw, onValueChange = { pw = it }, label = { Text("OpenWrt root 密码（扫码自动填入）") }, visualTransformation = PasswordVisualTransformation(), modifier = Modifier.fillMaxWidth(), singleLine = true)
        state.connError?.let { Text(it, color = Color(0xFFEF4444), fontSize = 12.sp) }

        Button(onClick = { state.saveAndConnect(host, pw); state.activeSheet = ActiveSheet.NONE }, enabled = pw.isNotBlank(), modifier = Modifier.fillMaxWidth()) {
            Text("保存并直连 F50 Pro")
        }

        // Shareable Pairing QR for handing off to boss's / second phone
        val qrPayload = state.pairingQrString
        if (qrPayload != null) {
            OutlinedButton(
                onClick = {
                    LiquidGlassHaptics.selection(view)
                    showMyQr = !showMyQr
                },
                modifier = Modifier.fillMaxWidth()
            ) {
                Icon(Icons.Rounded.QrCode2, null, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(6.dp))
                Text(if (showMyQr) "隐藏配对二维码" else "生成配对码（给另一台手机扫）")
            }

            if (showMyQr) {
                val qrBmp = remember(qrPayload) { QrHelper.generateQrBitmap(qrPayload, 512) }
                if (qrBmp != null) {
                    Surface(
                        shape = RoundedCornerShape(18.dp),
                        tonalElevation = 2.dp,
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Column(
                            modifier = Modifier.padding(14.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(14.dp))
                                    .background(Color.White)
                                    .padding(10.dp)
                            ) {
                                Image(
                                    bitmap = qrBmp.asImageBitmap(),
                                    contentDescription = "F50 Pro 配对二维码",
                                    contentScale = ContentScale.Fit,
                                    modifier = Modifier.size(180.dp)
                                )
                            }
                            Text(
                                "另一台手机在 F50 Pro App 点「扫码一键直连」扫此码即可免输密码",
                                fontSize = 11.5.sp,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                textAlign = TextAlign.Center
                            )
                        }
                    }
                }
            }
        }

        Text("离线演示预览（体验单 App 多机型自动适配）", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
            DeviceProfile.entries.forEach { profile ->
                OutlinedButton(
                    onClick = { state.enableDemo(profile); state.activeSheet = ActiveSheet.NONE },
                    contentPadding = PaddingValues(horizontal = 6.dp, vertical = 6.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    Text(profile.shortName, fontSize = 11.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }

        Text(
            "提示：先连上 F50 Pro Wi-Fi，再点上方「扫码一键直连」扫交付卡片右下角配对二维码，全程免输 root 密码。",
            fontSize = 11.5.sp,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
}

@Composable
private fun SmartImportSheetContent(state: F50State) {
    val ctx = LocalContext.current
    val scope = rememberCoroutineScope()
    var rawText by remember { mutableStateOf(state.incomingImportText) }
    var name by remember { mutableStateOf("proxy-network") }
    var errorMsg by remember { mutableStateOf<String?>(null) }
    val detected = remember(rawText) { runCatching { ProxyConfigImporter.inspect(rawText) }.getOrNull() }

    val filePicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            runCatching {
                ctx.contentResolver.openInputStream(uri)?.bufferedReader()?.use { it.readText() }
            }.getOrNull()?.let { rawText = it }
        }
    }

    val proxyQrScanner = rememberLauncherForActivityResult(ScanContract()) { result ->
        val contents = result.contents
        if (!contents.isNullOrBlank()) {
            rawText = contents
            errorMsg = null
        }
    }

    Column(Modifier.padding(20.dp).verticalScroll(rememberScrollState()).navigationBarsPadding(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text("导入代理网络配置", fontSize = 18.sp, fontWeight = FontWeight.Bold)
        Text("支持主流代理订阅链接 / Clash YAML / ss / vmess / vless(Reality) / trojan / hy2 / tuic / .conf，全本机离线转换。", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)

        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Button(onClick = {
                val cm = ctx.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                val clip = cm.primaryClip?.getItemAt(0)?.coerceToText(ctx)?.toString().orEmpty()
                if (clip.isNotBlank()) rawText = clip else errorMsg = "剪贴板为空"
            }, modifier = Modifier.weight(1f), contentPadding = PaddingValues(horizontal = 8.dp, vertical = 10.dp)) { Text("剪贴板", fontSize = 12.5.sp) }
            OutlinedButton(onClick = {
                val opts = ScanOptions().apply {
                    setDesiredBarcodeFormats(ScanOptions.QR_CODE)
                    setPrompt("扫描代理订阅或节点分享二维码")
                    setBeepEnabled(false)
                    setOrientationLocked(false)
                }
                proxyQrScanner.launch(opts)
            }, modifier = Modifier.weight(1f), contentPadding = PaddingValues(horizontal = 8.dp, vertical = 10.dp)) { Text("扫二维码", fontSize = 12.5.sp) }
            OutlinedButton(onClick = { filePicker.launch(arrayOf("*/*")) }, modifier = Modifier.weight(1f), contentPadding = PaddingValues(horizontal = 8.dp, vertical = 10.dp)) { Text("选文件", fontSize = 12.5.sp) }
        }

        detected?.let { kind ->
            Surface(color = Color(0xFF22C55E).copy(alpha = 0.14f), shape = RoundedCornerShape(14.dp), modifier = Modifier.fillMaxWidth()) {
                Text("已识别：${kind.summaryTitle}", modifier = Modifier.padding(12.dp), fontSize = 13.sp, fontWeight = FontWeight.Bold, color = Color(0xFF15803D))
            }
        }

        OutlinedTextField(value = rawText, onValueChange = { rawText = it; errorMsg = null }, label = { Text("粘贴订阅链接、节点列表或 YAML") }, minLines = 3, maxLines = 6, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(value = name, onValueChange = { name = it }, label = { Text("保存配置名 (.yaml)") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
        errorMsg?.let { Text(it, color = Color(0xFFEF4444), fontSize = 12.sp) }

        Button(
            onClick = {
                scope.launch {
                    runCatching { state.smartImport(rawText, name, stageOnly = false); state.activeSheet = ActiveSheet.NONE }
                        .onFailure { errorMsg = it.message }
                }
            },
            enabled = detected != null && !state.isBusy,
            modifier = Modifier.fillMaxWidth()
        ) { Text(if (state.isBusy) "处理中..." else "立即写入 F50 Pro 并启用") }

        OutlinedButton(
            onClick = {
                scope.launch {
                    runCatching { state.smartImport(rawText, name, stageOnly = true); state.activeSheet = ActiveSheet.NONE }
                        .onFailure { errorMsg = it.message }
                }
            },
            enabled = detected != null && !state.isBusy,
            modifier = Modifier.fillMaxWidth()
        ) { Text("先用手机网拉取暂存（连 F50 Pro 后一键推送）") }
    }
}

@Composable
private fun DiagnosticsSheetContent(state: F50State) {
    Column(Modifier.padding(20.dp).verticalScroll(rememberScrollState()).navigationBarsPadding(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("一键网络体检与自愈", fontSize = 18.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
            Button(onClick = { state.runDiagnostics() }, enabled = !state.isRunningDiag) { Text(if (state.isRunningDiag) "检测中" else "重测") }
        }
        state.diagSteps.forEach { step ->
            val color = when (step.state) {
                DiagState.PASS -> Color(0xFF22C55E); DiagState.WARN -> Color(0xFFF59E0B); DiagState.FAIL -> Color(0xFFEF4444); else -> Color.Gray
            }
            Surface(shape = RoundedCornerShape(14.dp), tonalElevation = 2.dp, modifier = Modifier.fillMaxWidth()) {
                Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(step.title, fontWeight = FontWeight.Bold, fontSize = 13.5.sp)
                    Text(step.detail, fontSize = 12.sp, color = color)
                    if (step.fixTitle != null && step.fixActionId != null) {
                        Button(onClick = { state.executeDiagFix(step.fixActionId) }, contentPadding = PaddingValues(horizontal = 12.dp, vertical = 4.dp)) {
                            Text(step.fixTitle, fontSize = 12.sp)
                        }
                    }
                }
            }
        }

        // Read-Only Network Optimization Audit (Safe on ALL OpenWrt devices; zero blind writes!)
        val audit = state.snapshot.networkAudit
        if (audit.available) {
            val ctx = LocalContext.current
            Surface(shape = RoundedCornerShape(16.dp), tonalElevation = 2.dp, modifier = Modifier.fillMaxWidth()) {
                Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("5G / OpenClash 调优体检（只读）", fontWeight = FontWeight.Bold, fontSize = 14.sp, modifier = Modifier.weight(1f))
                        Text(
                            if (audit.issueCount == 0) "5/5 全优" else "${audit.issueCount} 项可优化",
                            fontSize = 11.5.sp,
                            fontWeight = FontWeight.Bold,
                            color = if (audit.issueCount == 0) Color(0xFF22C55E) else Color(0xFFF59E0B)
                        )
                    }
                    audit.items.forEach { item ->
                        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(
                                (if (item.passed) "✓ " else "⚠ ") + item.title,
                                fontSize = 12.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                color = if (item.passed) Color(0xFF22C55E) else Color(0xFFF59E0B)
                            )
                            Text(item.detail, fontSize = 11.5.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                    Text(
                        "为保护未知固件不被写坏，App 仅做只读检测；F50 Pro 机主可复制命令在电脑运行带备份与回滚的一键优化脚本：",
                        fontSize = 11.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                        Button(
                            onClick = {
                                val cm = ctx.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                                cm.setPrimaryClip(ClipData.newPlainText("f50pro-opt", state.sshOptimizeCommand))
                                state.showToast("已复制一键优化 SSH 命令")
                            },
                            modifier = Modifier.weight(1f)
                        ) { Text("复制一键优化命令", fontSize = 12.sp) }
                        OutlinedButton(
                            onClick = {
                                val cm = ctx.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                                cm.setPrimaryClip(ClipData.newPlainText("f50pro-audit", state.sshAuditCommand))
                                state.showToast("已复制只读体检命令")
                            }
                        ) { Text("体检命令", fontSize = 12.sp) }
                    }
                }
            }
        }
    }
}

@Composable
private fun SubscriptionQuotaBar(quota: SubscriptionQuota) {
    Surface(
        shape = RoundedCornerShape(15.dp),
        tonalElevation = 2.dp,
        modifier = Modifier.fillMaxWidth()
    ) {
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("机场订阅剩余流量", fontSize = 12.5.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                Text(
                    "余 ${DeviceSnapshot.formatBytes(quota.remainingBytes)} / ${DeviceSnapshot.formatBytes(quota.totalBytes)}",
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.Bold,
                    color = if (quota.usedFraction > 0.85f) Color(0xFFF59E0B) else Color(0xFF22C55E),
                    fontFamily = FontFamily.Monospace
                )
            }
            LinearProgressIndicator(
                progress = { quota.usedFraction },
                modifier = Modifier.fillMaxWidth().height(5.dp).clip(CircleShape)
            )
            Row {
                Text("已用 ${DeviceSnapshot.formatBytes(quota.usedBytes)}", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
                quota.expireDateText?.let {
                    Text("到期：$it", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
    }
}

@Composable
private fun SiteSpeedTestPanel(state: F50State) {
    val view = LocalView.current
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        // 1. 6-Site Current Node Live Health Check (YouTube, X, ChatGPT, Google, Netflix, GitHub)
        Surface(
            shape = RoundedCornerShape(16.dp),
            tonalElevation = 2.dp,
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Column(Modifier.weight(1f)) {
                        Text("当前线路外站测速", fontSize = 13.sp, fontWeight = FontWeight.Bold)
                        Text(
                            state.activeResolvedNodeName.ifBlank { "尚未选中节点" },
                            fontSize = 11.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    Button(
                        onClick = {
                            LiquidGlassHaptics.selection(view)
                            state.probeAllSitesForCurrentNode()
                        },
                        enabled = !state.isProbingSites && state.activeResolvedNodeName.isNotBlank(),
                        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 4.dp)
                    ) {
                        Text(if (state.isProbingSites) "测速中..." else "测 6 大外站", fontSize = 11.5.sp, fontWeight = FontWeight.Bold)
                    }
                }

                // 3x2 grid of 6 sites
                state.siteProbeResults.chunked(3).forEach { rowItems ->
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.fillMaxWidth()) {
                        rowItems.forEach { item ->
                            Row(
                                modifier = Modifier
                                    .weight(1f)
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.7f))
                                    .padding(horizontal = 8.dp, vertical = 6.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.SpaceBetween
                            ) {
                                Text(item.target.shortTitle, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
                                Text(
                                    item.statusText,
                                    fontSize = 10.5.sp,
                                    fontWeight = FontWeight.Bold,
                                    color = item.statusColor,
                                    fontFamily = FontFamily.Monospace,
                                    maxLines = 1
                                )
                            }
                        }
                    }
                }
            }
        }

        // 2. Per-Site Region Benchmark Target Picker (tap YouTube / X / ChatGPT -> tests ALL regions!)
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                "按网站测全部地区：${state.selectedSpeedTestTarget.title}",
                fontSize = 11.5.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.weight(1f)
            )
            TextButton(
                onClick = { state.selectFastestNode() },
                enabled = !state.isTestingDelay,
                contentPadding = PaddingValues(horizontal = 8.dp, vertical = 0.dp)
            ) {
                Text("一键选最快", fontSize = 11.5.sp, fontWeight = FontWeight.Bold)
            }
        }

        Row(
            modifier = Modifier.horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(7.dp)
        ) {
            SpeedTestTarget.entries.forEach { target ->
                FilterChip(
                    selected = state.selectedSpeedTestTarget == target,
                    onClick = {
                        LiquidGlassHaptics.selection(view)
                        state.testGroupDelay(target)
                    },
                    enabled = !state.isTestingDelay,
                    label = { Text(target.title, fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold) }
                )
            }
        }
    }
}

@Composable
private fun ProxySheetContent(state: F50State) {
    val group = state.proxyGroups.firstOrNull { it.name == state.selectedGroup } ?: state.proxyGroups.firstOrNull()
    Column(Modifier.padding(20.dp).verticalScroll(rememberScrollState()).navigationBarsPadding(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("地区节点与测速", fontSize = 18.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
            OutlinedButton(onClick = { state.activeSheet = ActiveSheet.SMART_IMPORT }) { Text("导入代理网络配置", fontSize = 12.sp, maxLines = 1) }
            Button(onClick = { state.testGroupDelay() }, enabled = !state.isTestingDelay) {
                Text(if (state.isTestingDelay) "测速中" else "测 ${state.selectedSpeedTestTarget.shortTitle}")
            }
        }
        if (group == null) {
            Text("尚未导入节点，点上方「导入代理网络配置」粘贴订阅链接或配置文件。", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        } else {
            state.subscriptionQuota?.let { SubscriptionQuotaBar(it) }
            SiteSpeedTestPanel(state = state)

            if (state.proxyGroups.size > 1) {
                Row(modifier = Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    state.proxyGroups.forEach { g ->
                        FilterChip(selected = g.name == group.name, onClick = { state.selectedGroup = g.name }, label = { Text(g.name, fontSize = 12.sp) })
                    }
                }
            }

            val cleanNodes = group.all.filter { !state.isInfoBannerNode(it) }
            val hiddenCount = group.all.size - cleanNodes.size
            cleanNodes.forEach { nodeName ->
                val node = state.proxyNodes[nodeName]
                val active = group.now == nodeName
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(if (active) MaterialTheme.colorScheme.primary.copy(alpha = 0.16f) else MaterialTheme.colorScheme.surfaceVariant)
                        .clickable { state.selectNode(group.name, nodeName) }
                        .padding(12.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(nodeName, fontWeight = if (active) FontWeight.Bold else FontWeight.Medium, modifier = Modifier.weight(1f))
                    Text(node?.delayText ?: "—", color = node?.delayColor ?: Color.Gray, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
                }
            }
            if (hiddenCount > 0) {
                Text("已自动隐藏 $hiddenCount 条机场公告/广告节点，防止误选", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

@Composable
private fun RepeaterSheetContent(state: F50State) {
    var selected by remember { mutableStateOf<ScannedWifi?>(null) }
    var pw by remember { mutableStateOf("") }
    Column(Modifier.padding(20.dp).verticalScroll(rememberScrollState()).navigationBarsPadding(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("酒店 / 公司 Wi-Fi 中继", fontSize = 18.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
            Button(onClick = { state.scanWifi() }, enabled = !state.isScanningWifi) { Text(if (state.isScanningWifi) "扫描中" else "重新扫描") }
        }
        if (state.snapshot.repeaterConnected) {
            OutlinedButton(onClick = { state.disconnectRepeater(); state.activeSheet = ActiveSheet.NONE }, modifier = Modifier.fillMaxWidth()) {
                Text("断开中继（${state.snapshot.repeaterSsid}）恢复纯 5G 热点")
            }
        }
        selected?.let { target ->
            OutlinedTextField(value = pw, onValueChange = { pw = it }, label = { Text("输入 ${target.ssid} 密码") }, visualTransformation = PasswordVisualTransformation(), modifier = Modifier.fillMaxWidth(), singleLine = true)
            Button(onClick = { state.connectRepeater(target, pw); state.activeSheet = ActiveSheet.NONE }, modifier = Modifier.fillMaxWidth()) {
                Text("保存并连接中继（25 秒防失联）")
            }
        }
        state.scannedWifi.forEach { w ->
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(12.dp))
                    .background(MaterialTheme.colorScheme.surfaceVariant)
                    .clickable { selected = w; pw = "" }
                    .padding(12.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(Icons.Rounded.Wifi, null, tint = Color(0xFF06B6D4))
                Spacer(Modifier.width(10.dp))
                Column(Modifier.weight(1f)) {
                    Text(w.ssid, fontWeight = FontWeight.SemiBold)
                    Text("${w.band.uppercase()} · CH ${w.channel} · ${w.signal} dBm", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
    }
}

@Composable
private fun QuickToolsSheetContent(state: F50State) {
    val ctx = LocalContext.current
    var ssid by remember { mutableStateOf(state.snapshot.apSsid) }
    var pw by remember { mutableStateOf("") }
    var revealWifiPw by remember { mutableStateOf(false) }

    Column(
        Modifier
            .padding(20.dp)
            .verticalScroll(rememberScrollState())
            .navigationBarsPadding(),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Text("热点设置与双系统", fontSize = 18.sp, fontWeight = FontWeight.Bold)

        // Instant Share Wi-Fi QR Card (Colleagues scan phone camera to connect!)
        Surface(shape = RoundedCornerShape(18.dp), tonalElevation = 2.dp, modifier = Modifier.fillMaxWidth()) {
            Column(
                Modifier.padding(14.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text("亮码分享本机 Wi-Fi", fontSize = 14.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
                    Text(state.snapshot.apBand, fontSize = 11.sp, fontFamily = FontFamily.Monospace, color = MaterialTheme.colorScheme.primary)
                }
                if (state.snapshot.apPassword.isNotBlank()) {
                    val wifiBmp = remember(state.snapshot.wifiQrString) { QrHelper.generateQrBitmap(state.snapshot.wifiQrString, 480) }
                    if (wifiBmp != null) {
                        Box(Modifier.clip(RoundedCornerShape(14.dp)).background(Color.White).padding(10.dp)) {
                            Image(bitmap = wifiBmp.asImageBitmap(), contentDescription = "Wi-Fi 分享二维码", modifier = Modifier.size(168.dp))
                        }
                    }
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Column(Modifier.weight(1f)) {
                            Text("名称：${state.snapshot.apSsid}", fontSize = 12.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
                            Text("密码：${if (revealWifiPw) state.snapshot.apPassword else "••••••••"}", fontSize = 12.sp, fontFamily = FontFamily.Monospace, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        OutlinedButton(onClick = { revealWifiPw = !revealWifiPw }, contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp)) {
                            Text(if (revealWifiPw) "隐藏" else "查看", fontSize = 11.5.sp)
                        }
                        Button(onClick = {
                            val cm = ctx.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                            cm.setPrimaryClip(ClipData.newPlainText("Wi-Fi", state.snapshot.apPassword))
                            state.showToast("Wi-Fi 密码已复制")
                        }, contentPadding = PaddingValues(horizontal = 10.dp, vertical = 4.dp)) {
                            Text("复制", fontSize = 11.5.sp)
                        }
                    }
                    Text("同事/朋友用手机自带相机扫此码即可直接连入免小火箭 Wi-Fi", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                } else {
                    Text("连上 F50 Pro 真机后将自动生成本机 Wi-Fi 扫码分享卡片", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }

        OutlinedTextField(value = ssid, onValueChange = { ssid = it }, label = { Text("本机 Wi-Fi 名称") }, modifier = Modifier.fillMaxWidth(), singleLine = true)
        OutlinedTextField(value = pw, onValueChange = { pw = it }, label = { Text("新 Wi-Fi 密码（至少 8 位）") }, visualTransformation = PasswordVisualTransformation(), modifier = Modifier.fillMaxWidth(), singleLine = true)
        Button(onClick = { state.updateHotspot(ssid, pw); state.activeSheet = ActiveSheet.NONE }, enabled = ssid.isNotBlank() && pw.length >= 8, modifier = Modifier.fillMaxWidth()) {
            Text("保存新 Wi-Fi 名称与密码")
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            OutlinedButton(onClick = { state.switchToAndroid(); state.activeSheet = ActiveSheet.NONE }, modifier = Modifier.weight(1f)) { Text("切原厂安卓") }
            OutlinedButton(onClick = { state.rebootRouter(); state.activeSheet = ActiveSheet.NONE }, modifier = Modifier.weight(1f)) { Text("重启设备") }
        }
    }
}

@Composable
private fun AddonsSheetContent(state: F50State) {
    Column(Modifier.padding(20.dp).verticalScroll(rememberScrollState()).navigationBarsPadding(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text("OpenWrt ${state.firmware.openwrtVersion}", fontSize = 17.sp, fontWeight = FontWeight.Bold)
                Text("可用存储 ${state.firmware.diskFreeMb} MB · ${state.firmware.kernel}", fontSize = 11.5.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Button(onClick = { state.checkFirmwareUpdate() }, enabled = !state.isCheckingFw) { Text(if (state.isCheckingFw) "检查中" else "检查更新") }
        }
        state.addons.forEach { addon ->
            Row(
                modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(MaterialTheme.colorScheme.surfaceVariant).padding(12.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(Modifier.weight(1f)) {
                    Text(addon.name, fontWeight = FontWeight.SemiBold, fontSize = 13.5.sp)
                    Text("${addon.id} · v${addon.version}", fontSize = 11.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Switch(checked = addon.enabled, enabled = !addon.protectedUi, onCheckedChange = { state.toggleAddon(addon) })
            }
        }
    }
}

@Composable
private fun ManualSheetContent() {
    Column(Modifier.padding(20.dp).verticalScroll(rememberScrollState()).navigationBarsPadding(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text("中兴 F50 Pro 随身说明书", fontSize = 18.sp, fontWeight = FontWeight.Bold)
        ManualBlock("01 · 实机外观方位", "顶部：RESET 孔（勿随意戳）\n右侧：红色实体功能键（盲操核心）\n左侧：双面 Nano-SIM 卡槽（上 SIM1 / 下 SIM2）\n底部：USB Type-C（5V⎓2.0A，无内置电池）\n正面黑条：Wi-Fi 灯 + 信号条灯 + 红 5G+ 标")
        ManualBlock("02 · OpenWrt 3 秒记灯口诀", "信号紫灯 = 自动代理开（免小火箭）｜ 信号绿灯 = 原生直连\nWi-Fi 黄/白灯 = 5G 流量卡 ｜ Wi-Fi 青/蓝灯 = Wi-Fi 中继")
        ManualBlock("03 · 右侧红键盲操", "1× 短按：切有效 SIM 卡\n2× 连按：一键开关 OpenClash\n3× 连按：5G / Wi-Fi 中继互换\n长按 5 秒：OpenWrt ↔ 原厂 Android 双系统互切")
        ManualBlock("04 · 原厂安卓对照（槽 _a）", "Wi-Fi 灯白=5GHz / 蓝=2.4GHz；信号灯白=电信/外置1，蓝=移动/外置2，绿=联通，红=无服务。支持安卓手机 NFC 碰正面 N 区连原厂 Wi-Fi。")
    }
}

@Composable
private fun ManualBlock(title: String, body: String) {
    Surface(shape = RoundedCornerShape(14.dp), tonalElevation = 2.dp, modifier = Modifier.fillMaxWidth()) {
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(title, fontWeight = FontWeight.Bold, fontSize = 13.5.sp)
            Text(body, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, lineHeight = 18.sp)
        }
    }
}

@Composable
private fun WebAdminSheetContent(state: F50State) {
    val ctx = LocalContext.current
    var portal by remember { mutableIntStateOf(state.webAdminStartPortal) }
    var preparedUrl by remember { mutableStateOf<String?>(null) }

    val targetUrl = remember(portal, state.routerHost, state.snapshot.mihomoPort, state.snapshot.mihomoSecret) {
        val h = state.routerHost.trim()
        if (portal == 0) {
            "http://$h/cgi-bin/luci/"
        } else {
            val sec = if (state.snapshot.mihomoSecret.isNotBlank()) "&secret=${Uri.encode(state.snapshot.mihomoSecret)}" else ""
            "http://$h:${state.snapshot.mihomoPort}/ui/metacubexd/?hostname=$h&port=${state.snapshot.mihomoPort}$sec"
        }
    }

    LaunchedEffect(targetUrl, portal) {
        preparedUrl = null
        if (portal == 0 && state.routerPassword.isNotBlank()) {
            val cookie = state.fetchLuciCookieForWeb()
            if (!cookie.isNullOrBlank()) {
                val cm = CookieManager.getInstance()
                cm.setAcceptCookie(true)
                cm.setCookie("http://${state.routerHost}/cgi-bin/luci/", "$cookie; path=/cgi-bin/luci/")
                cm.flush()
            }
        }
        preparedUrl = targetUrl
    }

    Column(modifier = Modifier.fillMaxWidth().fillMaxHeight(0.92f).navigationBarsPadding()) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            FilterChip(selected = portal == 0, onClick = { portal = 0 }, label = { Text("OpenWrt 后台") })
            FilterChip(selected = portal == 1, onClick = { portal = 1 }, label = { Text("OpenClash 面板") })
            Spacer(Modifier.weight(1f))
            TextButton(onClick = {
                runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(targetUrl))) }
            }) { Text("浏览器打开", fontSize = 12.sp) }
        }
        val urlToLoad = preparedUrl
        if (urlToLoad == null) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    CircularProgressIndicator()
                    Text("正在免密登录 ${state.routerHost}...", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        } else {
            AndroidView(
                factory = { context ->
                    WebView(context).apply {
                        settings.javaScriptEnabled = true
                        settings.domStorageEnabled = true
                        webViewClient = WebViewClient()
                        loadUrl(urlToLoad)
                    }
                },
                update = { wv -> if (wv.url != urlToLoad) wv.loadUrl(urlToLoad) },
                modifier = Modifier.fillMaxSize()
            )
        }
    }
}
