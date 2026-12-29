package com.shmetro.toolbox

import android.graphics.Color
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import com.shmetro.toolbox.ui.screens.BackupSyncScreen
import com.shmetro.toolbox.ui.screens.FareCalculatorScreen
import com.shmetro.toolbox.ui.screens.MetroMapScreen
import com.shmetro.toolbox.ui.screens.PassHomeScreen
import com.shmetro.toolbox.ui.screens.PassPlannerScreen
import com.shmetro.toolbox.ui.screens.PassRideLogScreen
import com.shmetro.toolbox.ui.screens.PolicyDialog
import com.shmetro.toolbox.ui.screens.SettingsScreen
import com.shmetro.toolbox.ui.screens.TrainCheckInScreen
import com.shmetro.toolbox.ui.theme.MetroTab
import com.shmetro.toolbox.ui.theme.RelayBottomNavBar
import com.shmetro.toolbox.ui.theme.RelayMosaicBackground
import com.shmetro.toolbox.ui.theme.RelayToastBanner
import com.shmetro.toolbox.ui.theme.RelayToolboxTheme
import com.shmetro.toolbox.ui.theme.resolveIsDark
import com.shmetro.toolbox.viewmodel.ToolboxViewModel
import kotlinx.coroutines.delay

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            val viewModel: ToolboxViewModel = viewModel()
            val state by viewModel.state.collectAsState()
            val isDark = resolveIsDark(state.preferences.colorScheme)

            LaunchedEffect(isDark) {
                enableEdgeToEdge(
                    statusBarStyle = if (isDark) {
                        SystemBarStyle.dark(Color.TRANSPARENT)
                    } else {
                        SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT)
                    },
                    navigationBarStyle = if (isDark) {
                        SystemBarStyle.dark(Color.TRANSPARENT)
                    } else {
                        SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT)
                    }
                )
            }

            RelayToolboxTheme(preferences = state.preferences) {
                ShMetroToolboxApp(viewModel = viewModel)
            }
        }
    }
}

private sealed interface SubRoute {
    data class RideLog(val origin: String? = null, val dest: String? = null) : SubRoute
    data object PassPlanner : SubRoute
    data object Settings : SubRoute
    data object BackupSync : SubRoute
}

@Composable
private fun ShMetroToolboxApp(viewModel: ToolboxViewModel) {
    var selectedTab by remember { mutableStateOf(MetroTab.PASS_HOME) }
    var subRoute by remember { mutableStateOf<SubRoute?>(null) }
    var showingPolicy by remember { mutableStateOf(false) }
    var toastMessage by remember { mutableStateOf<String?>(null) }
    var toastSerial by remember { mutableStateOf(0) }

    fun showToast(msg: String) {
        toastMessage = msg
        toastSerial++
    }

    LaunchedEffect(toastSerial) {
        if (toastMessage != null) {
            delay(2200)
            toastMessage = null
        }
    }

    BackHandler(enabled = subRoute != null) {
        subRoute = null
    }

    Box(modifier = Modifier.fillMaxSize()) {
        RelayMosaicBackground()

        val activeSub = subRoute
        if (activeSub != null) {
            when (activeSub) {
                is SubRoute.RideLog -> PassRideLogScreen(
                    viewModel = viewModel,
                    initialOrigin = activeSub.origin,
                    initialDest = activeSub.dest,
                    onBack = { subRoute = null },
                    onShowToast = ::showToast
                )
                SubRoute.PassPlanner -> PassPlannerScreen(
                    viewModel = viewModel,
                    onBack = { subRoute = null },
                    onOpenPolicy = { showingPolicy = true },
                    onShowToast = ::showToast
                )
                SubRoute.Settings -> SettingsScreen(
                    viewModel = viewModel,
                    onOpenBackup = { subRoute = SubRoute.BackupSync },
                    onOpenPolicy = { showingPolicy = true },
                    onClose = { subRoute = null }
                )
                SubRoute.BackupSync -> BackupSyncScreen(
                    viewModel = viewModel,
                    onBack = { subRoute = null },
                    onShowToast = ::showToast
                )
            }
        } else {
            Column(modifier = Modifier.fillMaxSize()) {
                Box(modifier = Modifier.weight(1f)) {
                    when (selectedTab) {
                        MetroTab.PASS_HOME -> PassHomeScreen(
                            viewModel = viewModel,
                            onOpenRideLog = { subRoute = SubRoute.RideLog() },
                            onOpenPlanner = { subRoute = SubRoute.PassPlanner },
                            onOpenBackup = { subRoute = SubRoute.BackupSync },
                            onOpenSettings = { subRoute = SubRoute.Settings },
                            onOpenPolicy = { showingPolicy = true },
                            onJumpToMap = { selectedTab = MetroTab.METRO_MAP },
                            onShowToast = ::showToast
                        )
                        MetroTab.FARE_CALCULATOR -> FareCalculatorScreen(
                            viewModel = viewModel,
                            onOpenPlanner = { subRoute = SubRoute.PassPlanner },
                            onOpenRideLogWithRoute = { o, d -> subRoute = SubRoute.RideLog(o, d) },
                            onOpenSettings = { subRoute = SubRoute.Settings },
                            onOpenPolicy = { showingPolicy = true },
                            onShowToast = ::showToast
                        )
                        MetroTab.METRO_MAP -> MetroMapScreen(
                            viewModel = viewModel,
                            onOpenBackup = { subRoute = SubRoute.BackupSync },
                            onOpenSettings = { subRoute = SubRoute.Settings },
                            onShowToast = ::showToast
                        )
                        MetroTab.FLEET -> TrainCheckInScreen(
                            viewModel = viewModel,
                            onOpenBackup = { subRoute = SubRoute.BackupSync },
                            onOpenSettings = { subRoute = SubRoute.Settings },
                            onShowToast = ::showToast
                        )
                    }
                }

                RelayBottomNavBar(
                    selected = selectedTab,
                    onSelect = { selectedTab = it }
                )
            }
        }

        AnimatedVisibility(
            visible = toastMessage != null,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier
                .align(Alignment.TopCenter)
                .statusBarsPadding()
                .padding(top = 60.dp)
        ) {
            toastMessage?.let { RelayToastBanner(message = it) }
        }
    }

    if (showingPolicy) {
        PolicyDialog(onDismiss = { showingPolicy = false })
    }
}
