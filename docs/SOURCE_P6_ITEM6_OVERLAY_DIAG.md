# 只读排查：色板点击被系统无障碍悬浮层吞掉

## 现象

外观页「主题色」色板连续两次点击后，截图字节完全一致（`222296 B`，SHA256 相同），UI 无任何变化；同一页面「外观模式」「语言」等行的点击有时生效、有时不生效。

## 只读证据（未修改任何系统设置/授权/服务状态）

`adb shell settings get secure enabled_accessibility_services`：

```
hello.litiaotiao.app/hello.litiaotiao.app.LttService:
com.samsung.android.carlink/...AccessibilityService:
com.samsung.android.smartmirroring/...LelinkAccessibilityService:
com.samsung.android.app.sreminder/...ShoppingAssistantService:
com.samsung.android.app.sreminder/...JourneyAccessibilityService:
com.samsung.android.app.sreminder/...SmartBillAccessibilityService
```

`adb shell dumpsys accessibility` 中该服务的绑定信息：

```
Service[label=♥李跳跳2.2, id=hello.litiaotiao.app/.LttService,
        capabilities=33,
        eventTypes=[TYPE_VIEW_CLICKED, TYPE_WINDOWS_CHANGED],
        notificationTimeout=1, ...]
```

`adb shell dumpsys window windows`：

```
Window #0 Window{39f9c01 u0 hello.litiaotiao.app}:
  mOwnerUid=10380 showForAllUsers=false
  package=hello.litiaotiao.app appop=CREATE_ACCESSIBILITY_OVERLAY
```

## 结论

- 拦截者：**李跳跳 2.2**（`hello.litiaotiao.app`，uid 10380），以 `TYPE_ACCESSIBILITY_OVERLAY` 拥有全屏点击优先级，并监听 `TYPE_VIEW_CLICKED` / `TYPE_WINDOWS_CHANGED`（`notificationTimeout=1ms`）。
- 它的悬浮层是 display 0 的**最顶层窗口**，因此命中判定先到它；命中后不再下发给 MAZHA，表现为「点击无反应」。
- 这与 MAZHA 的布局/回调无关：`dumpsys input` 里 MAZHA 的 `FocusedWindows ... result='OK'`，页面内其它区域点击正常。

## 处置

按本轮约束，未关闭、未修改该无障碍服务，也未改动任何系统设置。真机验收中凡是落在该悬浮层命中区的操作，一律如实记 `NOT_TESTED`，不据此改判代码。

后续若要复验色板，需要用户在设备上**手动**临时关闭该无障碍服务，或把测试点移到不受其覆盖的区域；两者都需要用户侧操作，执行侧不代做。
