package com.shmetro.toolbox

import android.graphics.Color
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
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
    var subRouteStack by remember { mutableStateOf<List<SubRoute>>(emptyList()) }
    var showingPolicy by remember { mutableStateOf(false) }
    var toastMessage by remember { mutableStateOf<String?>(null) }
    var toastSerial by remember { mutableStateOf(0) }

    val subRoute = subRouteStack.lastOrNull()
    fun pushSubRoute(route: SubRoute) {
        if (subRouteStack.lastOrNull() != route) {
            subRouteStack = subRouteStack + route
        }
    }
    fun popSubRoute() {
        if (subRouteStack.isNotEmpty()) {
            subRouteStack = subRouteStack.dropLast(1)
        }
    }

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

    BackHandler(enabled = subRouteStack.isNotEmpty()) {
        popSubRoute()
    }

    Box(modifier = Modifier.fillMaxSize()) {
        RelayMosaicBackground()

        // Smooth spring slide + fade navigation between main tabs and sub-screens
        AnimatedContent(
            targetState = subRoute,
            transitionSpec = {
                val enteringSub = targetState != null && initialState == null
                val exitingSub = targetState == null && initialState != null
                when {
                    enteringSub -> (slideInHorizontally(
                        animationSpec = spring(dampingRatio = 0.86f, stiffness = Spring.StiffnessMediumLow)
                    ) { it / 4 } + fadeIn(tween(180))) togetherWith
                        (slideOutHorizontally(tween(180)) { -it / 10 } + fadeOut(tween(140)))
                    exitingSub -> (slideInHorizontally(tween(180)) { -it / 10 } + fadeIn(tween(160))) togetherWith
                        (slideOutHorizontally(
                            animationSpec = spring(dampingRatio = 0.88f, stiffness = Spring.StiffnessMedium)
                        ) { it / 4 } + fadeOut(tween(150)))
                    else -> fadeIn(tween(160)) togetherWith fadeOut(tween(140))
                }
            },
            label = "rootNavigation"
        ) { activeSub ->
            if (activeSub != null) {
                when (activeSub) {
                    is SubRoute.RideLog -> PassRideLogScreen(
                        viewModel = viewModel,
                        initialOrigin = activeSub.origin,
                        initialDest = activeSub.dest,
                        onBack = ::popSubRoute,
                        onShowToast = ::showToast
                    )
                    SubRoute.PassPlanner -> PassPlannerScreen(
                        viewModel = viewModel,
                        onBack = ::popSubRoute,
                        onOpenPolicy = { showingPolicy = true },
                        onShowToast = ::showToast
                    )
                    SubRoute.Settings -> SettingsScreen(
                        viewModel = viewModel,
                        onOpenBackup = { pushSubRoute(SubRoute.BackupSync) },
                        onOpenPolicy = { showingPolicy = true },
                        onClose = ::popSubRoute
                    )
                    SubRoute.BackupSync -> BackupSyncScreen(
                        viewModel = viewModel,
                        onBack = ::popSubRoute,
                        onShowToast = ::showToast
                    )
                }
            } else {
                Column(modifier = Modifier.fillMaxSize()) {
                    Box(modifier = Modifier.weight(1f)) {
                        AnimatedContent(
                            targetState = selectedTab,
                            transitionSpec = {
                                val dir = if (targetState.ordinal >= initialState.ordinal) 1 else -1
                                (fadeIn(tween(150)) + slideInHorizontally(
                                    animationSpec = spring(dampingRatio = 0.88f, stiffness = 520f)
                                ) { dir * (it / 24) }) togetherWith
                                    (fadeOut(tween(110)) + slideOutHorizontally(tween(110)) { -dir * (it / 28) })
                            },
                            label = "tabSwitch"
                        ) { tab ->
                            when (tab) {
                                MetroTab.PASS_HOME -> PassHomeScreen(
                                    viewModel = viewModel,
                                    onOpenRideLog = { pushSubRoute(SubRoute.RideLog()) },
                                    onOpenPlanner = { pushSubRoute(SubRoute.PassPlanner) },
                                    onOpenBackup = { pushSubRoute(SubRoute.BackupSync) },
                                    onOpenSettings = { pushSubRoute(SubRoute.Settings) },
                                    onOpenPolicy = { showingPolicy = true },
                                    onJumpToMap = { selectedTab = MetroTab.METRO_MAP },
                                    onShowToast = ::showToast
                                )
                                MetroTab.FARE_CALCULATOR -> FareCalculatorScreen(
                                    viewModel = viewModel,
                                    onOpenPlanner = { pushSubRoute(SubRoute.PassPlanner) },
                                    onOpenRideLogWithRoute = { o, d -> pushSubRoute(SubRoute.RideLog(o, d)) },
                                    onOpenSettings = { pushSubRoute(SubRoute.Settings) },
                                    onOpenPolicy = { showingPolicy = true },
                                    onShowToast = ::showToast
                                )
                                MetroTab.METRO_MAP -> MetroMapScreen(
                                    viewModel = viewModel,
                                    onOpenBackup = { pushSubRoute(SubRoute.BackupSync) },
                                    onOpenSettings = { pushSubRoute(SubRoute.Settings) },
                                    onShowToast = ::showToast
                                )
                                MetroTab.FLEET -> TrainCheckInScreen(
                                    viewModel = viewModel,
                                    onOpenBackup = { pushSubRoute(SubRoute.BackupSync) },
                                    onOpenSettings = { pushSubRoute(SubRoute.Settings) },
                                    onShowToast = ::showToast
                                )
                            }
                        }
                    }

                    RelayBottomNavBar(
                        selected = selectedTab,
                        onSelect = { selectedTab = it }
                    )
                }
            }
        }

        // Cult UI / Dynamic Island inspired spring-drop status toast
        AnimatedVisibility(
            visible = toastMessage != null,
            enter = slideInVertically(
                animationSpec = spring(dampingRatio = 0.78f, stiffness = 460f)
            ) { -it } + scaleIn(initialScale = 0.92f) + fadeIn(tween(140)),
            exit = slideOutVertically(tween(160)) { -it } + scaleOut(targetScale = 0.94f) + fadeOut(tween(140)),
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
