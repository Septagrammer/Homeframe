import Foundation

enum L10n {
    private static var usesRussian: Bool {
        Locale.preferredLanguages.first?.lowercased().hasPrefix("ru") == true
    }

    static var homeAccessWaiting: String { usesRussian ? "Ожидание доступа к Apple Home" : "Waiting for Apple Home access" }
    static var homeAccessDescription: String { usesRussian ? "Разреши доступ к Дому в системном диалоге." : "Allow access to Home in the system dialog." }
    static var homeAccessDenied: String { usesRussian ? "Нет доступа к Apple Home" : "Apple Home access is unavailable" }
    static var homeAccessDeniedDescription: String { usesRussian ? "Разреши доступ к Дому в системных настройках. Устройства Home Assistant останутся доступны отдельно." : "Allow Home access in System Settings. Home Assistant devices remain available separately." }
    static var noDevicesTitle: String { usesRussian ? "Устройств пока нет" : "No devices yet" }
    static var noDevicesDescription: String { usesRussian ? "Добавь устройство в Apple Home или Home Assistant, затем обнови список." : "Add a device to Apple Home or Home Assistant, then refresh the list." }
    static var roomUnavailable: String { usesRussian ? "Комната больше недоступна" : "Room is no longer available" }
    static var roomUnavailableDescription: String { usesRussian ? "Она могла быть переименована, объединена или удалена. Вернись к списку комнат." : "It may have been renamed, merged, or removed. Return to the room list." }
    static var unassignedRoom: String { usesRussian ? "Без комнаты" : "Unassigned" }
    static var refresh: String { usesRussian ? "Обновить" : "Refresh" }
    static var refreshHelp: String { usesRussian ? "Обновить состояния устройств" : "Refresh device states" }
    static var settings: String { usesRussian ? "Настройки" : "Settings" }
    static var manageDevice: String { usesRussian ? "Управление устройством" : "Manage device" }
    static var editDevice: String { usesRussian ? "Изменить" : "Edit" }
    static var deviceName: String { usesRussian ? "Название устройства" : "Device name" }
    static var save: String { usesRussian ? "Сохранить" : "Save" }
    static var move: String { usesRussian ? "Переместить" : "Move" }
    static var appleHome: String { "Apple Home" }
    static var homeAssistant: String { "Home Assistant" }
    static var appleHomeRoom: String { usesRussian ? "Комната Apple Home" : "Apple Home room" }
    static var homeAssistantArea: String { usesRussian ? "Зона Home Assistant" : "Home Assistant area" }
    static var keepCurrentRoom: String { usesRussian ? "Не менять" : "Keep current" }
    static var removeFromAppleHome: String { usesRussian ? "Удалить из Apple Home" : "Remove from Apple Home" }
    static var removeAccessoryTitle: String { usesRussian ? "Удалить устройство из Apple Home?" : "Remove device from Apple Home?" }
    static var removeAccessoryMessage: String { usesRussian ? "Устройство будет удалено из Apple Home. Это не удалит интеграцию или физическое устройство." : "This removes the accessory from Apple Home. It does not delete its integration or physical device." }
    static var delete: String { usesRussian ? "Удалить" : "Delete" }
    static var cancel: String { usesRussian ? "Отмена" : "Cancel" }
    static var homeAssistantRemovalNotice: String { usesRussian ? "Home Assistant не поддерживает одно универсальное безопасное удаление устройства: оно может принадлежать общей интеграции. Удаление выполняется в настройках исходной интеграции, поэтому Homeframe не будет удалять её автоматически." : "Home Assistant has no universally safe device-delete action: a device can belong to a shared integration. Remove it from the source integration instead; Homeframe will not delete that integration automatically." }
    static var theme: String { usesRussian ? "Тема" : "Theme" }
    static var accentColor: String { usesRussian ? "Акцентный цвет" : "Accent colour" }
    static var showSourceBadges: String { usesRussian ? "Показывать плашки источников" : "Show source badges" }
    static var sourceBadgesDescription: String { usesRussian ? "Показывает Apple Home, Home Assistant и Philips Hue Bridge на карточках устройств." : "Shows Apple Home, Home Assistant, and Philips Hue Bridge on device cards." }
    static var close: String { usesRussian ? "Закрыть" : "Close" }
    static var done: String { usesRussian ? "Готово" : "Done" }
    static var back: String { usesRussian ? "Назад" : "Back" }
    static var continueAction: String { usesRussian ? "Продолжить" : "Continue" }
    static var notNow: String { usesRussian ? "Не сейчас" : "Not now" }
    static var offline: String { usesRussian ? "не в сети" : "offline" }
    static var mergedServices: String { usesRussian ? "Несколько сервисов объединены в одно устройство" : "Multiple services are combined into one device" }
    static var additionalDetails: String { usesRussian ? "Дополнительные данные" : "Additional details" }
    static var noAdditionalDetails: String { usesRussian ? "Для этого устройства нет дополнительных данных." : "No additional details are available for this device." }
    static var unavailable: String { usesRussian ? "Недоступно" : "Unavailable" }
    static var smoke: String { usesRussian ? "Дым" : "Smoke" }
    static var carbonMonoxide: String { usesRussian ? "Угарный газ" : "Carbon monoxide" }
    static var gas: String { usesRussian ? "Газ" : "Gas" }
    static var leak: String { usesRussian ? "Протечка" : "Leak" }
    static var tamper: String { usesRussian ? "Вскрытие" : "Tamper" }
    static var contact: String { usesRussian ? "Дверь или окно" : "Door or window" }
    static var motion: String { usesRussian ? "Движение" : "Motion" }
    static var occupancy: String { usesRussian ? "Присутствие" : "Occupancy" }
    static var battery: String { usesRussian ? "Батарея" : "Battery" }
    static var temperature: String { usesRussian ? "Температура" : "Temperature" }
    static var humidity: String { usesRussian ? "Влажность" : "Humidity" }
    static var noSmokeDetected: String { usesRussian ? "Дыма нет" : "No smoke detected" }
    static var smokeDetected: String { usesRussian ? "Обнаружен дым" : "Smoke detected" }
    static var noCarbonMonoxideDetected: String { usesRussian ? "Угарного газа нет" : "No carbon monoxide detected" }
    static var carbonMonoxideDetected: String { usesRussian ? "Обнаружен угарный газ" : "Carbon monoxide detected" }
    static var noGasDetected: String { usesRussian ? "Газа нет" : "No gas detected" }
    static var gasDetected: String { usesRussian ? "Обнаружен газ" : "Gas detected" }
    static var noLeakDetected: String { usesRussian ? "Протечки нет" : "No leak detected" }
    static var leakDetected: String { usesRussian ? "Обнаружена протечка" : "Leak detected" }
    static var tamperNormal: String { usesRussian ? "Без вскрытия" : "Normal" }
    static var tamperDetected: String { usesRussian ? "Обнаружено вскрытие" : "Tampering detected" }
    static var closed: String { usesRussian ? "Закрыто" : "Closed" }
    static var open: String { usesRussian ? "Открыто" : "Open" }
    static var noMotionDetected: String { usesRussian ? "Движения нет" : "No motion detected" }
    static var motionDetected: String { usesRussian ? "Обнаружено движение" : "Motion detected" }
    static var batteryNormal: String { usesRussian ? "Батарея в норме" : "Battery normal" }
    static var batteryLow: String { usesRussian ? "Низкий заряд" : "Battery low" }
    static var powerOn: String { usesRussian ? "Включено" : "On" }
    static var powerOff: String { usesRussian ? "Выключено" : "Off" }
    static var powerLoading: String { usesRussian ? "Читаю состояние…" : "Reading state…" }
    static var coverLoading: String { usesRussian ? "Читаю положение…" : "Reading position…" }
    static var noPowerControl: String { usesRussian ? "У этого аксессуара нет доступного управления питанием." : "This accessory does not expose a writable power control." }
    static var powerStateUnavailable: String { usesRussian ? "Текущее состояние питания недоступно." : "The current power state is unavailable." }
    static var noCoverControl: String { usesRussian ? "У этого окна нет доступного управления положением." : "This window does not expose a writable position control." }
    static var brightness: String { usesRussian ? "Яркость" : "Brightness" }
    static var colour: String { usesRussian ? "Цвет" : "Colour" }
    static var saturation: String { usesRussian ? "Насыщенность" : "Saturation" }
    static var colourTemperature: String { usesRussian ? "Температура цвета" : "Colour temperature" }
    static var roomLights: String { usesRussian ? "Свет в комнате" : "Room lights" }
    static var scenes: String { usesRussian ? "Сцены" : "Scenes" }
    static var saveCurrentLighting: String { usesRussian ? "Сохранить текущий свет" : "Save current lighting" }
    static var sceneName: String { usesRussian ? "Название сцены" : "Scene name" }
    static var noScenesTitle: String { usesRussian ? "Здесь пока нет сцен" : "No scenes yet" }
    static var noScenesDescription: String { usesRussian ? "Создай сцену из текущего света в комнате." : "Create one from the room’s current lighting." }
    static var noSceneLights: String { usesRussian ? "В этой комнате нет доступных ламп для сцены." : "This room has no available lights to save in a scene." }
    static var sceneNameRequired: String { usesRussian ? "Укажи название сцены." : "Enter a scene name." }
    static var sceneCreationFailed: String { usesRussian ? "Apple Home не создал сцену." : "Apple Home did not create the scene." }
    static var sceneCreationInProgress: String { usesRussian ? "Сцена сохраняется…" : "Saving the scene…" }
    static var sceneTargetsChanged: String { usesRussian ? "Набор ламп в комнате изменился. Открой создание сцены заново." : "The room’s light set changed. Reopen scene creation and try again." }
    static var connectHue: String { usesRussian ? "Подключить Philips Hue" : "Connect Philips Hue" }
    static var hueConnected: String { usesRussian ? "Подключено" : "Connected" }
    static var findingHue: String { usesRussian ? "Ищу Philips Hue…" : "Finding Philips Hue…" }
    static var huePairingBusy: String { usesRussian ? "Подключение Philips Hue ещё не завершено." : "Philips Hue pairing is still in progress." }
    static var connectHueAfterButton: String { usesRussian ? "Кнопка нажата — подключить" : "Button pressed — connect" }
    static var hueDirectReady: String { usesRussian ? "Сцены и палитры читаются напрямую с моста. Повторное подключение не требуется." : "Scenes and palettes are read directly from the bridge. No reconnection is needed." }
    static var hueNotConnected: String { usesRussian ? "Нажми «Подключить», затем в течение 25 секунд физическую кнопку на мосту." : "Press Connect, then the physical bridge button within 25 seconds." }
    static var findingHueStatus: String { usesRussian ? "Мост найден. Нажми физическую кнопку — подключение ждёт её до 25 секунд." : "Bridge found. Press its physical button — pairing is waiting for up to 25 seconds." }
    static var hueLinkButtonRequired: String { usesRussian ? "Нажми физическую кнопку на мосту и сразу повтори подключение." : "Press the physical bridge button, then connect again." }
    static var homeAssistantConnection: String { usesRussian ? "Подключение Home Assistant" : "Home Assistant connection" }
    static var homeAssistantURL: String { usesRussian ? "Локальный адрес" : "Local address" }
    static var homeAssistantToken: String { usesRussian ? "Токен доступа" : "Access token" }
    static var homeAssistantTokenHint: String { usesRussian ? "Оставь пустым, чтобы сохранить текущий токен" : "Leave blank to keep the current token" }
    static var homeAssistantConnect: String { usesRussian ? "Проверить и сохранить" : "Verify and save" }
    static var homeAssistantConnectedDirectly: String { usesRussian ? "Homeframe подключается напрямую. Отдельный мост или фоновое приложение не нужны." : "Homeframe connects directly. No separate bridge or background app is required." }
    static var homeAssistantNotConfigured: String { usesRussian ? "Home Assistant ещё не настроен в Homeframe." : "Home Assistant is not configured in Homeframe yet." }
    static var homeKitAlertsTitle: String { usesRussian ? "Алерты Apple Home" : "Apple Home alerts" }
    static var homeKitAlertsDescription: String { usesRussian ? "Проверяет и добавляет основные датчики двери, протечки, дыма, газа и CO в точный список HomeKit Bridge. Существующие устройства сохраняются." : "Verifies and adds primary door, leak, smoke, gas and CO sensors to the exact HomeKit Bridge allowlist. Existing accessories are preserved." }
    static var homeKitAlertsConfigure: String { usesRussian ? "Проверить и настроить" : "Verify and configure" }
    static var homeKitAlertsConfiguring: String { usesRussian ? "Проверяю HomeKit Bridge…" : "Verifying HomeKit Bridge…" }
    static var homeKitAlertsNeedsConnection: String { usesRussian ? "Сначала нужно подтвердить соединение с Home Assistant." : "Verify the Home Assistant connection first." }
    static var homeKitAlertsPhoneStep: String { usesRussian ? "После проверки включи «Уведомления об активности» для этих датчиков на каждом iPhone. Apple не разрешает Homeframe менять этот системный переключатель." : "After verification, enable Activity Notifications for these sensors on every iPhone. Apple does not allow Homeframe to change that system setting." }
    static func homeKitAlertsReady(alerts: Int, added: Int) -> String {
        usesRussian
            ? "Проверено датчиков: \(alerts). Добавлено в Apple Home: \(added)."
            : "Verified sensors: \(alerts). Added to Apple Home: \(added)."
    }
    static var setupWelcomeTitle: String { usesRussian ? "Добро пожаловать в Homeframe" : "Welcome to Homeframe" }
    static var setupWelcomeDescription: String { usesRussian ? "Подключи свои системы умного дома самостоятельно. Homeframe проверит каждое соединение и сохранит секреты только в Связке ключей." : "Connect your smart-home systems yourself. Homeframe verifies every connection and stores secrets only in Keychain." }
    static var setupConnectionsTitle: String { usesRussian ? "Настройка подключений" : "Connection setup" }
    static var integrations: String { usesRussian ? "Интеграции" : "Integrations" }
    static var integrationAvailableToConnect: String { usesRussian ? "Доступно для подключения" : "Available to connect" }
    static var integrationConfiguredUnavailable: String { usesRussian ? "Настройки сохранены, но соединение сейчас не подтверждено" : "Configuration is saved, but the connection is not currently verified" }
    static var manage: String { usesRussian ? "Управлять" : "Manage" }
    static var reconnect: String { usesRussian ? "Переподключить" : "Reconnect" }
    static var connect: String { usesRussian ? "Подключить" : "Connect" }
    static var openAction: String { usesRussian ? "Открыть" : "Open" }
    static var setupConnectionsDescription: String { usesRussian ? "Здесь можно подключить новую систему или восстановить существующее соединение. Рабочие настройки не удаляются при ошибке." : "Connect a new system or recover an existing connection. A failed attempt never removes working settings." }
    static var setupAppleHomeTitle: String { usesRussian ? "Подключение Apple Home" : "Connect Apple Home" }
    static var setupAppleHomeDescription: String { usesRussian ? "Homeframe запросит системное разрешение только после нажатия кнопки. Разрешение можно изменить позже в настройках macOS." : "Homeframe requests system permission only after you press the button. You can change it later in macOS Settings." }
    static var setupHomeAssistantTitle: String { usesRussian ? "Подключение Home Assistant" : "Connect Home Assistant" }
    static var setupHomeAssistantDescription: String { usesRussian ? "Укажи локальный адрес сервера и долгоживущий токен. Перед сохранением Homeframe проверит REST API и WebSocket." : "Enter the local server address and a long-lived access token. Homeframe verifies both REST and WebSocket before saving." }
    static var setupHueTitle: String { usesRussian ? "Подключение Philips Hue" : "Connect Philips Hue" }
    static var setupHueDescription: String { usesRussian ? "Homeframe найдёт мост в локальной сети. Во время первого подключения потребуется физически нажать его кнопку." : "Homeframe discovers the bridge on your local network. The first connection requires pressing its physical button." }
    static var setupReadyTitle: String { usesRussian ? "Всё готово" : "You’re ready" }
    static var setupReadyDescription: String { usesRussian ? "Подключённые системы уже готовы к работе. Пропущенные можно добавить позже через настройки Homeframe." : "Connected systems are ready. You can add skipped providers later from Homeframe Settings." }
    static var setupAppleHomeShort: String { usesRussian ? "Устройства, комнаты и сцены из приложения «Дом»" : "Devices, rooms, and scenes from the Home app" }
    static var setupHomeAssistantShort: String { usesRussian ? "Локальные интеграции, сенсоры и управление" : "Local integrations, sensors, and controls" }
    static var setupHueShort: String { usesRussian ? "Сцены и палитры напрямую с моста" : "Scenes and palettes directly from the bridge" }
    static var setupStart: String { usesRussian ? "Начать настройку" : "Start setup" }
    static var setupConnecting: String { usesRussian ? "Подключение…" : "Connecting…" }
    static var setupOpenHomeframe: String { usesRussian ? "Открыть Homeframe" : "Open Homeframe" }
    static var setupConnected: String { usesRussian ? "Подключено" : "Connected" }
    static var setupSkipped: String { usesRussian ? "Пропущено" : "Skipped" }
    static var setupNotConnected: String { usesRussian ? "Не подключено" : "Not connected" }
    static var setupConnectionVerified: String { usesRussian ? "Соединение проверено" : "Connection verified" }
    static var setupSavedNotVerified: String { usesRussian ? "Настройка сохранена, но сейчас не проверена" : "Saved, but not currently verified" }
    static var setupConnectionFailed: String { usesRussian ? "Не удалось подключиться" : "Connection failed" }
    static var setupWaitingForPermission: String { usesRussian ? "Ожидание разрешения" : "Waiting for permission" }
    static var setupAppleHomeConnected: String { usesRussian ? "Apple Home подключён" : "Apple Home connected" }
    static var setupAppleHomeConnectedDescription: String { usesRussian ? "Homeframe получил доступ к домам и будет обновлять их через системный HomeKit API." : "Homeframe can access your homes and will keep them updated through the system HomeKit API." }
    static var setupAppleHomeDenied: String { usesRussian ? "Доступ к Apple Home запрещён" : "Apple Home access denied" }
    static var setupAppleHomeNotConnectedDescription: String { usesRussian ? "Нажми кнопку, когда будешь готов увидеть системный запрос доступа." : "Press the button when you are ready for the system permission prompt." }
    static var connectAppleHome: String { usesRussian ? "Подключить Apple Home" : "Connect Apple Home" }
    static var openSystemSettings: String { usesRussian ? "Открыть системные настройки" : "Open System Settings" }
    static var setupHomeAssistantTokenHelp: String { usesRussian ? "Создай токен в профиле Home Assistant: профиль → Долгоживущие токены доступа. При повторной настройке поле можно оставить пустым, чтобы сохранить текущий токен." : "Create a token in Home Assistant Profile → Long-lived access tokens. During reconfiguration, leave it blank to keep the current token." }
    static var setupHueButtonRequired: String { usesRussian ? "Нужна кнопка на мосту" : "Bridge button required" }
    static var setupHueTemporarilyUnavailable: String { usesRussian ? "Мост временно недоступен" : "Bridge temporarily unavailable" }
    static func setupProgress(_ step: Int, total: Int) -> String {
        usesRussian ? "Шаг \(step) из \(total)" : "Step \(step) of \(total)"
    }
    static func hueRetrying(_ message: String, attempt: Int) -> String {
        usesRussian
            ? "Связь с Philips Hue прервалась. Повтор \(attempt) из 3. Последние подтверждённые сцены сохранены. \(message)"
            : "The Philips Hue connection was interrupted. Retry \(attempt) of 3. The last verified scenes remain visible. \(message)"
    }
    static func hueStale(_ message: String) -> String {
        usesRussian
            ? "Philips Hue недоступен. Показаны последние подтверждённые сцены. \(message)"
            : "Philips Hue is unavailable. Showing the last verified scenes. \(message)"
    }
    static var noBrightnessControl: String { usesRussian ? "У этой лампы нет доступного управления яркостью." : "This light does not expose a writable brightness control." }
    static var noColourControl: String { usesRussian ? "У этой лампы нет доступного управления цветом." : "This light does not expose writable colour controls." }
    static var fanMode: String { usesRussian ? "Режим" : "Mode" }
    static var fanSpeed: String { usesRussian ? "Скорость" : "Speed" }
    static var airQualityLabel: String { usesRussian ? "Качество воздуха" : "Air quality" }
    static var filterLifetime: String { usesRussian ? "Ресурс фильтра" : "Filter lifetime" }
    static var unsupportedFanSpeed: String { usesRussian ? "Очиститель не поддерживает управление скоростью." : "This purifier does not support speed control." }
    static var unsupportedFanMode: String { usesRussian ? "Очиститель не поддерживает выбранный режим." : "This purifier does not support the selected mode." }
    static var homeAssistantBridgeUnavailable: String { usesRussian ? "Не удалось подключиться к Home Assistant в локальной сети." : "Unable to connect to Home Assistant on the local network." }
    static var homeAssistantDataStale: String { usesRussian ? "Данные Home Assistant могут быть устаревшими. Повторяю подключение." : "Home Assistant data may be stale. Retrying the connection." }
    static var homeAssistantCommandNotConfirmed: String { usesRussian ? "Home Assistant принял команду, но устройство не подтвердило новое состояние." : "Home Assistant accepted the command, but the device did not confirm the new state." }
    static var operationInProgress: String { usesRussian ? "Для этого устройства уже выполняется изменение." : "A change for this device is already in progress." }
    static var retry: String { usesRussian ? "Повторить" : "Retry" }
    static func roomCommandPartial(succeeded: Int, total: Int) -> String {
        usesRussian
            ? "Команда выполнена для \(succeeded) из \(total) устройств. Состояние обновлено; повтори действие для оставшихся."
            : "The command completed for \(succeeded) of \(total) devices. State was refreshed; retry for the remaining devices."
    }
    static func sceneCleanupFailed(original: String, cleanup: String) -> String {
        usesRussian
            ? "Не удалось сохранить сцену: \(original). Также не удалось удалить незавершённую сцену: \(cleanup). Удали её вручную в Apple Home."
            : "The scene could not be saved: \(original). Its incomplete action set also could not be removed: \(cleanup). Remove it manually in Apple Home."
    }
    static func partialChangeResult(succeeded: String, failed: String) -> String {
        usesRussian
            ? "Изменения применены частично. Готово: \(succeeded). Ошибка: \(failed)."
            : "Changes were applied partially. Completed: \(succeeded). Failed: \(failed)."
    }

    static func powerLabel(_ name: String) -> String { usesRussian ? "Питание \(name)" : "Power for \(name)" }
    static func roomPowerLabel(_ name: String) -> String { usesRussian ? "Свет в комнате \(name)" : "Room lights in \(name)" }
    static func roomBrightnessLabel(_ name: String) -> String { usesRussian ? "Яркость света в комнате \(name)" : "Room-light brightness in \(name)" }
    static func coverLabel(_ name: String) -> String { usesRussian ? "Положение окна \(name)" : "Position for \(name)" }
    static func coverOpen(percent: Int) -> String { usesRussian ? "Открыто на \(percent)%" : "Open \(percent)%" }
    static func airQuality(_ value: String) -> String {
        let localized = airQualityValue(value)
        return usesRussian ? "Воздух: \(localized)" : "Air: \(localized)"
    }
    static func airQualityValue(_ value: String) -> String {
        switch value.lowercased() {
        case "excellent": usesRussian ? "Отличное" : "Excellent"
        case "good": usesRussian ? "Хорошее" : "Good"
        case "moderate", "fair": usesRussian ? "Среднее" : "Moderate"
        case "inferior": usesRussian ? "Ниже среднего" : "Inferior"
        case "poor": usesRussian ? "Плохое" : "Poor"
        case "very poor": usesRussian ? "Очень плохое" : "Very poor"
        default: value
        }
    }
    static func fanModeName(_ value: String) -> String {
        switch value.lowercased() {
        case "manual": usesRussian ? "Ручной" : "Manual"
        case "auto", "automatic": usesRussian ? "Авто" : "Auto"
        case "pet": usesRussian ? "Питомцы" : "Pet"
        case "sleep": usesRussian ? "Сон" : "Sleep"
        default: value.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
    static func themeName(_ theme: AppTheme) -> String {
        switch theme {
        case .system: usesRussian ? "Системная" : "System"
        case .light: usesRussian ? "Светлая" : "Light"
        case .dark: usesRussian ? "Тёмная" : "Dark"
        }
    }
    static func accentName(_ accent: AppAccent) -> String {
        switch accent {
        case .orange: usesRussian ? "Оранжевый" : "Orange"
        case .blue: usesRussian ? "Синий" : "Blue"
        case .green: usesRussian ? "Зелёный" : "Green"
        case .purple: usesRussian ? "Фиолетовый" : "Purple"
        case .pink: usesRussian ? "Розовый" : "Pink"
        }
    }
}
