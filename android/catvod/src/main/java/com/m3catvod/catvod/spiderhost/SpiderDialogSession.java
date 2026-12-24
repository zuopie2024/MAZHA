package com.m3catvod.catvod.spiderhost;

import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.google.gson.JsonPrimitive;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.function.Function;

/**
 * Pure-Java mirror of FongMi's SpiderDialog contract. Everything validation-related is decided
 * here (not in the Android view), so behavior is deterministic and testable on the JVM. The UI
 * renders {@link #snapshot()} and forwards clicks through {@link #submit(String, Map)}.
 *
 * <p>Compared with upstream, invalid payloads are reported with stable
 * {@link SpiderHostException} codes and a timeout can be applied by the service.</p>
 */
public final class SpiderDialogSession {
    public interface RefreshListener {
        void onRefresh(SpiderDialogSession session);
    }

    public static final int DEFAULT_QRCODE_SIZE = 220;

    private final String id;
    private final Function<String, CompletableFuture<String>> callback;
    private final RefreshListener refreshListener;
    private final CompletableFuture<String> result = new CompletableFuture<>();
    private final LinkedHashMap<String, InputState> inputs = new LinkedHashMap<>();
    private final List<ButtonSpec> buttons = new ArrayList<>();
    private final String title;
    private final boolean copyable;
    private final boolean cancelable;
    private final boolean defaultButtons;
    private final int qrcodeSize;
    private String message;
    private String qrcode;
    private String image = "";
    private boolean busy;
    private String activeButton;
    private boolean finished;
    private Object actionToken;
    private ButtonSpec actionButton;
    private CompletableFuture<String> actionFuture;

    private SpiderDialogSession(String id, String title, boolean copyable, boolean cancelable,
                                boolean defaultButtons, int qrcodeSize, String message,
                                Function<String, CompletableFuture<String>> callback,
                                RefreshListener refreshListener) {
        this.id = id;
        this.title = title;
        this.copyable = copyable;
        this.cancelable = cancelable;
        this.defaultButtons = defaultButtons;
        this.qrcodeSize = qrcodeSize;
        this.message = message;
        this.callback = callback;
        this.refreshListener = refreshListener;
    }

    /** Parse dialog options. Throws {@link SpiderHostException#INVALID_OPTIONS} on bad input. */
    public static SpiderDialogSession parse(String options, Function<String, CompletableFuture<String>> callback,
                                            RefreshListener refreshListener) {
        if (options == null) throw invalid("options is missing");
        JsonElement parsed;
        try {
            parsed = JsonParser.parseString(options);
        } catch (RuntimeException error) {
            throw invalid("options is not valid JSON: " + error.getMessage());
        }
        if (parsed == null || !parsed.isJsonObject()) throw invalid("options must be a JSON object");
        JsonObject json = parsed.getAsJsonObject();
        String id = Long.toHexString(System.nanoTime()) + "-" + Integer.toHexString(System.identityHashCode(json));
        boolean copyable = flag(json, "copyable", false);
        boolean cancelable = flag(json, "cancelable", true);
        int qrcodeSize = readQrcodeSize(json);
        SpiderDialogSession session = new SpiderDialogSession(
                id,
                optString(json, "title", ""),
                copyable,
                cancelable,
                !json.has("buttons"),
                qrcodeSize,
                optString(json, "message", ""),
                callback,
                refreshListener);
        session.readInitial(json);
        return session;
    }

    private static SpiderHostException invalid(String message) {
        return new SpiderHostException(SpiderHostException.INVALID_OPTIONS, message);
    }

    private void readInitial(JsonObject json) {
        if (json.has("qrcode")) qrcode = readQrcode(json.get("qrcode"));
        if (json.has("image")) image = readImage(json.get("image"));
        if (json.has("inputs")) {
            JsonElement raw = json.get("inputs");
            if (raw == null || !raw.isJsonArray()) throw invalid("Dialog inputs must be an array");
            for (JsonElement item : raw.getAsJsonArray()) {
                if (item == null || !item.isJsonObject()) throw invalid("Dialog input must be an object");
                addInput(item.getAsJsonObject());
            }
        }
        if (json.has("buttons")) {
            JsonElement raw = json.get("buttons");
            if (raw == null || !raw.isJsonArray()) throw invalid("Dialog buttons must be an array");
            JsonArray array = raw.getAsJsonArray();
            if (array.size() < 1 || array.size() > 3) throw invalid("Dialog requires 1 to 3 buttons");
            Set<String> ids = new HashSet<>();
            for (JsonElement item : array) {
                if (item == null || !item.isJsonObject()) throw invalid("Dialog button must be an object");
                addButton(item.getAsJsonObject(), ids);
            }
        } else {
            ButtonSpec ok = new ButtonSpec("ok", "OK", true, allInputNames(), true);
            buttons.add(ok);
        }
    }

    private Set<String> allInputNames() {
        return new java.util.LinkedHashSet<>(inputs.keySet());
    }

    private void addInput(JsonObject field) {
        String name = requiredString(field, "name", "Dialog input name is required");
        if (isBlank(name)) throw invalid("Dialog input names must be nonempty and unique");
        if (inputs.containsKey(name)) throw invalid("Dialog input names must be nonempty and unique");
        String type = optString(field, "type", "text");
        boolean multiple = "multiselect".equals(type);
        if (!"text".equals(type) && !"textarea".equals(type) && !"phone".equals(type)
                && !"number".equals(type) && !"password".equals(type) && !"select".equals(type) && !multiple) {
            throw invalid("Unsupported dialog input type: " + type);
        }
        boolean required = flag(field, "required", false);
        boolean enabled = flag(field, "enabled", true);
        int min = inputLimit(field, multiple ? "minItems" : "minLength", 0);
        int max = inputLimit(field, multiple ? "maxItems" : "maxLength", Integer.MAX_VALUE);
        if (max < min) throw invalid("Invalid dialog input limits");
        List<Choice> choices = Collections.emptyList();
        if (multiple || "select".equals(type)) {
            if (!field.has("options")) throw invalid("Dialog choices require at least one option");
            choices = readChoices(field.get("options"));
        }
        InputState state = new InputState(
                name, type,
                optString(field, "label", name),
                optString(field, "helperText", ""),
                required, min, max, choices, multiple, enabled);
        Object value = multiple ? Collections.emptyList() : "";
        if (field.has("value")) value = parseRawValue(field.get("value"), state);
        setValue(state, value);
        inputs.put(name, state);
    }

    private List<Choice> readChoices(JsonElement raw) {
        if (raw == null || !raw.isJsonArray()) throw invalid("Dialog options must be an array");
        JsonArray items = raw.getAsJsonArray();
        if (items.size() == 0) throw invalid("Dialog choices require at least one option");
        List<Choice> choices = new ArrayList<>();
        Set<String> values = new HashSet<>();
        for (JsonElement element : items) {
            if (element == null || !element.isJsonObject()) throw invalid("Dialog option must be an object");
            JsonObject option = element.getAsJsonObject();
            String id = strictString(option.get("value"), "Dialog option values must be nonempty unique strings");
            if (isBlank(id) || !values.add(id)) {
                throw invalid("Dialog option values must be nonempty unique strings");
            }
            String label;
            if (option.has("label")) {
                label = strictString(option.get("label"), "Dialog option labels must be nonempty strings");
                if (isBlank(label)) throw invalid("Dialog option labels must be nonempty strings");
            } else {
                label = id;
            }
            choices.add(new Choice(id, label));
        }
        return choices;
    }

    private void addButton(JsonObject button, Set<String> ids) {
        String id = requiredString(button, "id", "Dialog button id is required");
        String label = requiredString(button, "label", "Dialog button label is required");
        if (isBlank(id) || isBlank(label) || !ids.add(id)) {
            throw invalid("Dialog buttons require unique ids and nonempty labels");
        }
        boolean close = flag(button, "close", true);
        if (!close && callback == null) throw invalid("Nonclosing dialog buttons require callback");
        boolean enabled = flag(button, "enabled", true);
        Set<String> names;
        if (button.has("validate")) {
            JsonElement raw = button.get("validate");
            if (raw == null || !raw.isJsonArray()) throw invalid("Dialog validate must be an array");
            names = new HashSet<>();
            for (JsonElement element : raw.getAsJsonArray()) {
                String name = strictString(element, "Unknown dialog input: " + element);
                if (!inputs.containsKey(name)) throw invalid("Unknown dialog input: " + name);
                names.add(name);
            }
        } else {
            names = allInputNames();
        }
        buttons.add(new ButtonSpec(id, label, close, names, enabled));
    }

    private static int readQrcodeSize(JsonObject json) {
        if (!json.has("qrcodeSize")) return DEFAULT_QRCODE_SIZE;
        JsonElement raw = json.get("qrcodeSize");
        int value = integerNumber(raw, "Dialog qrcodeSize must be a whole number from 1 to " + DEFAULT_QRCODE_SIZE, 1, DEFAULT_QRCODE_SIZE);
        return value;
    }

    private static int inputLimit(JsonObject field, String key, int fallback) {
        if (!field.has(key)) return fallback;
        return integerNumber(field.get(key), "Invalid dialog input limit: " + key, 0, Integer.MAX_VALUE);
    }

    private static int integerNumber(JsonElement raw, String message, int min, int max) {
        if (raw == null || !raw.isJsonPrimitive() || !raw.getAsJsonPrimitive().isNumber()) throw invalid(message);
        try {
            com.google.gson.JsonPrimitive primitive = raw.getAsJsonPrimitive();
            java.math.BigDecimal decimal = primitive.getAsBigDecimal();
            double asDouble = decimal.doubleValue();
            if (Double.isNaN(asDouble) || Double.isInfinite(asDouble)) throw invalid(message);
            int intValue = decimal.intValueExact();
            if (asDouble != (double) intValue) throw invalid(message);
            if (intValue < min || intValue > max) throw invalid(message);
            return intValue;
        } catch (ArithmeticException | NumberFormatException error) {
            throw invalid(message);
        }
    }

    private static boolean flag(JsonObject json, String name, boolean fallback) {
        if (!json.has(name)) return fallback;
        JsonElement raw = json.get(name);
        if (raw == null || !raw.isJsonPrimitive() || !raw.getAsJsonPrimitive().isBoolean()) {
            throw invalid("Dialog " + name + " must be a boolean");
        }
        return raw.getAsBoolean();
    }

    private static String strictString(JsonElement raw, String message) {
        if (raw == null || !raw.isJsonPrimitive() || !raw.getAsJsonPrimitive().isString()) throw invalid(message);
        return raw.getAsString();
    }

    private static String requiredString(JsonObject obj, String name, String message) {
        return strictString(obj.get(name), message);
    }

    /** org.json optString-like: missing/null fall back, primitives are stringified. */
    private static String optString(JsonObject obj, String name, String fallback) {
        if (!obj.has(name)) return fallback;
        JsonElement raw = obj.get(name);
        if (raw == null || raw.isJsonNull()) return fallback;
        if (raw.isJsonPrimitive()) return raw.getAsString();
        return raw.toString();
    }

    private static Object parseRawValue(JsonElement raw, InputState state) {
        if (state.multiple) {
            if (raw == null || !raw.isJsonArray()) throw invalid("Dialog multiselect values must be string arrays");
            List<String> list = new ArrayList<>();
            for (JsonElement item : raw.getAsJsonArray()) {
                String value = strictString(item, "Dialog multiselect values must be unique option strings");
                list.add(value);
            }
            return normalize(state, list);
        }
        return normalize(state, strictString(raw, "Dialog input values must be strings"));
    }

    /** Validate a raw UI/Gson value against the input's choice rules and normalize ordering. */
    private static Object normalize(InputState state, Object raw) {
        if (state.multiple) {
            if (!(raw instanceof List)) throw invalid("Dialog multiselect values must be string arrays");
            Set<String> seen = new HashSet<>();
            for (Object item : (List<?>) raw) {
                if (!(item instanceof String) || ((String) item).isEmpty() || !seen.add((String) item)) {
                    throw invalid("Dialog multiselect values must be unique option strings");
                }
                if (findChoice(state.choices, (String) item) == null) {
                    throw invalid("Unknown dialog select value: " + item);
                }
            }
            List<String> ordered = new ArrayList<>();
            for (Choice choice : state.choices) if (seen.contains(choice.value)) ordered.add(choice.value);
            return ordered;
        }
        if (!(raw instanceof String)) throw invalid("Dialog input values must be strings");
        String text = (String) raw;
        if (!state.choices.isEmpty() && !text.isEmpty() && findChoice(state.choices, text) == null) {
            throw invalid("Unknown dialog select value: " + text);
        }
        return text;
    }

    private static Choice findChoice(List<Choice> choices, String value) {
        if (value == null || value.isEmpty()) return null;
        for (Choice choice : choices) if (choice.value.equals(value)) return choice;
        return null;
    }

    private static void setValue(InputState state, Object value) {
        if (state.multiple) {
            @SuppressWarnings("unchecked")
            List<String> list = (List<String>) value;
            state.checked = new ArrayList<>(list);
        } else {
            state.textValue = (String) value;
        }
        state.error = null;
    }

    private static String readQrcode(JsonElement raw) {
        if (raw == null || !raw.isJsonPrimitive() || !raw.getAsJsonPrimitive().isString()
                || isBlank(raw.getAsString())) {
            throw invalid("Dialog qrcode must be a nonempty string");
        }
        return raw.getAsString();
    }

    private static String readImage(JsonElement raw) {
        if (raw == null || !raw.isJsonPrimitive() || !raw.getAsJsonPrimitive().isString()) {
            throw invalid("Dialog image must be a string");
        }
        String value = raw.getAsString();
        if (value.isEmpty()) return "";
        if (!value.startsWith("data:image/") || !value.contains(";base64,")) {
            throw invalid("Dialog image requires a base64 image data URI");
        }
        return value;
    }

    private static boolean isBlank(String value) {
        if (value == null) return true;
        for (int i = 0; i < value.length(); i++) {
            if (!Character.isWhitespace(value.charAt(i))) return false;
        }
        return true;
    }

    public String getId() {
        return id;
    }

    public CompletableFuture<String> getResult() {
        return result;
    }

    public synchronized boolean isFinished() {
        return finished;
    }

    public synchronized boolean isBusy() {
        return busy;
    }

    public boolean isCancelable() {
        return cancelable;
    }

    public boolean isCopyable() {
        return copyable;
    }

    public boolean isDefaultButtons() {
        return defaultButtons;
    }

    public String getTitle() {
        return title;
    }

    /**
     * Handle a button press from the UI. Values are the current widget values keyed by input name;
     * missing keys keep the session's current value. Validation failure keeps the dialog open.
     */
    public void submit(String buttonId, Map<String, ?> values) {
        Completion completion = null;
        boolean notify = false;
        Object token = null;
        String event = null;
        ButtonSpec button = null;
        synchronized (this) {
            if (finished || busy) return;
            button = findButton(buttonId);
            if (button == null || !button.enabled) return;
            if (values != null && !values.isEmpty()) {
                Map<InputState, Object> updates = new LinkedHashMap<>();
                try {
                    for (Map.Entry<String, ?> entry : values.entrySet()) {
                        InputState state = inputs.get(entry.getKey());
                        if (state == null) throw invalid("Unknown dialog input: " + entry.getKey());
                        updates.put(state, normalize(state, entry.getValue()));
                    }
                } catch (SpiderHostException error) {
                    completion = finishLocked(null, new SpiderHostException(SpiderHostException.SUBMIT_INVALID, error.getMessage()));
                }
                if (completion == null) {
                    for (Map.Entry<InputState, Object> update : updates.entrySet()) setValue(update.getKey(), update.getValue());
                }
            }
            if (completion == null) {
                boolean invalid = validateInputs(button);
                if (invalid) {
                    notify = true;
                } else {
                    event = inputEvent(button.id);
                    if (callback == null) {
                        completion = finishLocked(event, null);
                    } else {
                        busy = true;
                        activeButton = button.id;
                        token = new Object();
                        actionToken = token;
                        actionButton = button;
                        notify = true;
                    }
                }
            }
        }
        if (completion != null) {
            dispatch(completion, false);
        } else {
            if (notify) fireRefresh();
            if (token != null) startAction(token, button, event);
        }
    }

    private synchronized ButtonSpec findButton(String id) {
        for (ButtonSpec button : buttons) if (button.id.equals(id)) return button;
        return null;
    }

    private boolean validateInputs(ButtonSpec button) {
        InputState first = null;
        for (InputState state : inputs.values()) {
            state.error = null;
            if (state.enabled && button.fields.contains(state.name) && !validate(state) && first == null) first = state;
        }
        return first != null;
    }

    private static boolean validate(InputState state) {
        String value = state.multiple ? "" : state.textValue;
        int length = state.multiple ? state.checked.size() : value.codePointCount(0, value.length());
        if (state.required && (state.multiple ? state.checked.isEmpty() : isBlank(value))) {
            state.error = new InputError("required", 0, "");
        } else if (length > 0 && length < state.min) {
            state.error = new InputError(state.multiple ? "min_items" : "min_length", state.min, "");
        } else if (length > state.max) {
            state.error = new InputError(state.multiple ? "max_items" : "max_length", state.max, "");
        }
        return state.error == null;
    }

    private String inputEvent(String buttonId) {
        JsonObject event = new JsonObject();
        event.addProperty("button", buttonId);
        JsonObject values = new JsonObject();
        for (Map.Entry<String, InputState> entry : inputs.entrySet()) {
            InputState state = entry.getValue();
            if (state.multiple) {
                JsonArray array = new JsonArray();
                for (String item : state.checked) array.add(item);
                values.add(entry.getKey(), array);
            } else {
                values.addProperty(entry.getKey(), state.textValue);
            }
        }
        event.add("values", values);
        return event.toString();
    }

    /** Dialog callbacks may hop back into a JS engine; never run them on the Android UI thread. */
    private static final ExecutorService ACTIONS = Executors.newCachedThreadPool(runnable -> {
        Thread thread = new Thread(runnable, "spider-dialog-action");
        thread.setDaemon(true);
        return thread;
    });

    private void startAction(Object token, ButtonSpec button, String event) {
        ACTIONS.execute(() -> {
            CompletableFuture<String> future;
            Throwable failure = null;
            try {
                future = callback.apply(event);
                if (future == null) throw new NullPointerException("Dialog callback returned null");
            } catch (Throwable error) {
                future = null;
                failure = error;
            }
            if (failure != null) {
                completeAction(token, null, failure);
                return;
            }
            synchronized (this) {
                if (finished || token != actionToken) {
                    future.cancel(true);
                    return;
                }
                actionFuture = future;
            }
            CompletableFuture<String> current = future;
            current.whenComplete((update, error) -> completeAction(token, update, error));
        });
    }

    private void completeAction(Object token, String update, Throwable error) {
        Completion completion = null;
        boolean keepOpen = false;
        synchronized (this) {
            if (finished || token != actionToken) return;
            actionToken = null;
            actionFuture = null;
            busy = false;
            activeButton = null;
            ButtonSpec action = actionButton;
            actionButton = null;
            if (error != null) {
                completion = finishLocked(null, callbackError(error));
            } else if (action == null) {
                completion = finishLocked(null, new SpiderHostException(SpiderHostException.CALLBACK_INVALID, "callback has no originating button"));
            } else {
                try {
                    JsonObject patch;
                    if (update == null) {
                        patch = new JsonObject();
                    } else {
                        JsonElement parsed = JsonParser.parseString(update);
                        if (parsed == null || !parsed.isJsonObject()) throw new IllegalArgumentException("Dialog callback update must be a JSON object");
                        patch = parsed.getAsJsonObject();
                    }
                    completion = applyPatch(patch, action);
                    if (completion == null) keepOpen = true;
                } catch (RuntimeException failure) {
                    completion = finishLocked(null, new SpiderHostException(SpiderHostException.CALLBACK_INVALID, String.valueOf(failure.getMessage())));
                }
            }
        }
        if (completion != null) dispatch(completion, false);
        else if (keepOpen) fireRefresh();
    }

    private Completion applyPatch(JsonObject patch, ButtonSpec button) {
        if (patch.has("qrcode")) qrcode = readQrcode(patch.get("qrcode"));
        if (patch.has("message")) {
            String value = strictString(patch.get("message"), "Dialog message must be a string");
            message = value;
        }
        if (patch.has("image")) image = readImage(patch.get("image"));
        if (patch.has("values")) {
            JsonElement raw = patch.get("values");
            if (raw == null || !raw.isJsonObject()) throw new IllegalArgumentException("Dialog values must be an object");
            Map<InputState, Object> updates = new LinkedHashMap<>();
            for (Map.Entry<String, JsonElement> entry : raw.getAsJsonObject().entrySet()) {
                InputState state = inputs.get(entry.getKey());
                if (state == null) throw new IllegalArgumentException("Unknown dialog input: " + entry.getKey());
                updates.put(state, parseRawValueTree(entry.getValue(), state));
            }
            for (Map.Entry<InputState, Object> update : updates.entrySet()) setValue(update.getKey(), update.getValue());
        }
        if (patch.has("inputs")) {
            JsonElement raw = patch.get("inputs");
            if (raw == null || !raw.isJsonArray()) throw new IllegalArgumentException("Dialog inputs update must be an array");
            Map<InputState, Boolean> updates = new LinkedHashMap<>();
            for (JsonElement item : raw.getAsJsonArray()) {
                if (item == null || !item.isJsonObject()) throw new IllegalArgumentException("Dialog input update must be an object");
                JsonObject entry = item.getAsJsonObject();
                String name = strictString(entry.get("name"), "Dialog input update requires name");
                InputState state = inputs.get(name);
                if (state == null) throw new IllegalArgumentException("Unknown dialog input: " + name);
                boolean enabled = flagLenient(entry, "enabled", state.enabled);
                if (updates.put(state, enabled) != null) throw new IllegalArgumentException("Duplicate dialog input update");
            }
            for (Map.Entry<InputState, Boolean> update : updates.entrySet()) update.getKey().enabled = update.getValue();
        }
        if (patch.has("buttons")) {
            JsonElement raw = patch.get("buttons");
            if (raw == null || !raw.isJsonArray()) throw new IllegalArgumentException("Dialog buttons update must be an array");
            Map<ButtonSpec, Boolean> updates = new LinkedHashMap<>();
            for (JsonElement item : raw.getAsJsonArray()) {
                if (item == null || !item.isJsonObject()) throw new IllegalArgumentException("Dialog button update must be an object");
                JsonObject entry = item.getAsJsonObject();
                String id = strictString(entry.get("id"), "Dialog button update requires id");
                ButtonSpec spec = findButtonById(id);
                if (spec == null) throw new IllegalArgumentException("Unknown dialog button: " + id);
                boolean enabled = flagLenient(entry, "enabled", spec.enabled);
                if (updates.put(spec, enabled) != null) throw new IllegalArgumentException("Duplicate dialog button update");
            }
            for (Map.Entry<ButtonSpec, Boolean> update : updates.entrySet()) update.getKey().enabled = update.getValue();
        }
        boolean invalid = false;
        if (patch.has("errors")) {
            JsonElement raw = patch.get("errors");
            if (raw == null || !raw.isJsonObject()) throw new IllegalArgumentException("Dialog errors must be an object");
            for (Map.Entry<String, JsonElement> entry : raw.getAsJsonObject().entrySet()) {
                InputState state = inputs.get(entry.getKey());
                if (state == null) throw new IllegalArgumentException("Unknown dialog input: " + entry.getKey());
                JsonElement value = entry.getValue();
                if (value == null || value.isJsonNull()) {
                    state.error = null;
                } else {
                    String error = strictString(value, "Dialog error must be a string");
                    state.error = error.isEmpty() ? null : new InputError("custom", 0, error);
                    if (!error.isEmpty()) invalid = true;
                }
            }
        }
        boolean close = flagLenient(patch, "close", button.close);
        if (close && !invalid) {
            return finishLocked(inputEvent(button.id), null);
        }
        return null;
    }

    private static Object parseRawValueTree(JsonElement raw, InputState state) {
        if (state.multiple) {
            if (raw == null || !raw.isJsonArray()) throw new IllegalArgumentException("Dialog multiselect values must be string arrays");
            List<String> list = new ArrayList<>();
            for (JsonElement item : raw.getAsJsonArray()) {
                list.add(strictStringInPatch(item, "Dialog multiselect values must be unique option strings"));
            }
            return normalizeInPatch(state, list);
        }
        return normalizeInPatch(state, strictStringInPatch(raw, "Dialog input values must be strings"));
    }

    private static Object normalizeInPatch(InputState state, Object raw) {
        try {
            return normalize(state, raw);
        } catch (SpiderHostException error) {
            throw new IllegalArgumentException(error.getMessage());
        }
    }

    private static String strictStringInPatch(JsonElement raw, String message) {
        if (raw == null || !raw.isJsonPrimitive() || !raw.getAsJsonPrimitive().isString()) {
            throw new IllegalArgumentException(message);
        }
        return raw.getAsString();
    }

    private static boolean flagLenient(JsonObject json, String name, boolean fallback) {
        if (!json.has(name)) return fallback;
        JsonElement raw = json.get(name);
        if (raw == null || !raw.isJsonPrimitive() || !raw.getAsJsonPrimitive().isBoolean()) {
            throw new IllegalArgumentException("Dialog " + name + " must be a boolean");
        }
        return raw.getAsBoolean();
    }

    private synchronized ButtonSpec findButtonById(String id) {
        for (ButtonSpec button : buttons) if (button.id.equals(id)) return button;
        return null;
    }

    private static SpiderHostException callbackError(Throwable error) {
        SpiderHostException known = SpiderHostException.from(error);
        if (error instanceof SpiderHostException) return known;
        String message = error == null ? "callback failed" : error.getMessage();
        if (message == null || message.isEmpty()) message = error == null ? "callback failed" : error.toString();
        return new SpiderHostException(SpiderHostException.CALLBACK_FAILED, message);
    }

    /** Fail an active session (e.g. QR encode/image decode failed in the UI). */
    public void fail(String code, String message) {
        Completion completion;
        synchronized (this) {
            if (finished) return;
            completion = finishLocked(null, new SpiderHostException(code, message));
        }
        dispatch(completion, false);
    }

    /** Service-side timeout. */
    public void timeout() {
        Completion completion;
        synchronized (this) {
            if (finished) return;
            completion = finishLocked(null, new SpiderHostException(SpiderHostException.TIMEOUT, "dialog timed out"));
        }
        dispatch(completion, false);
    }

    /** User dismissed the dialog (back/outside/cancel). Completes normally with null. */
    public void dismissByUser() {
        Completion completion;
        synchronized (this) {
            if (finished) return;
            completion = finishLocked(null, null);
            completion.present = true;
        }
        dispatch(completion, false);
    }

    /** The caller cancelled the returned future, or the service is tearing the session down. */
    public void cancelByOwner() {
        CompletableFuture<String> pending;
        synchronized (this) {
            if (finished) return;
            finished = true;
            busy = false;
            activeButton = null;
            actionToken = null;
            actionButton = null;
            pending = actionFuture;
            actionFuture = null;
        }
        if (pending != null) pending.cancel(true);
    }

    private Completion finishLocked(String value, Throwable error) {
        finished = true;
        busy = false;
        activeButton = null;
        actionToken = null;
        actionButton = null;
        CompletableFuture<String> pending = actionFuture;
        actionFuture = null;
        Completion completion = new Completion();
        completion.present = true;
        completion.value = value;
        completion.error = error;
        completion.cancelAction = pending;
        return completion;
    }

    private void dispatch(Completion completion, boolean notify) {
        if (completion == null) return;
        if (completion.cancelAction != null) completion.cancelAction.cancel(true);
        if (completion.error != null) result.completeExceptionally(completion.error);
        else if (completion.present) result.complete(completion.value);
        if (notify) fireRefresh();
    }

    private void fireRefresh() {
        if (refreshListener == null) return;
        try {
            refreshListener.onRefresh(this);
        } catch (RuntimeException failure) {
            // UI failures must not break validation state; surface as a presenter failure.
            fail(SpiderHostException.PRESENTER_FAILED, String.valueOf(failure.getMessage()));
        }
    }

    public synchronized JsonObject snapshot() {
        JsonObject out = new JsonObject();
        out.addProperty("id", id);
        out.addProperty("title", title);
        out.addProperty("message", message);
        out.addProperty("copyable", copyable);
        out.addProperty("cancelable", cancelable);
        out.addProperty("defaultButtons", defaultButtons);
        out.addProperty("qrcodeSize", qrcodeSize);
        if (qrcode != null) out.addProperty("qrcode", qrcode);
        out.addProperty("image", image);
        out.addProperty("busy", busy);
        if (activeButton != null) out.addProperty("activeButton", activeButton);
        JsonArray inputArray = new JsonArray();
        for (InputState state : inputs.values()) {
            JsonObject item = new JsonObject();
            item.addProperty("name", state.name);
            item.addProperty("type", state.type);
            item.addProperty("label", state.label);
            item.addProperty("helperText", state.helperText);
            item.addProperty("required", state.required);
            item.addProperty("min", state.min);
            item.addProperty("max", state.max);
            item.addProperty("enabled", state.enabled && !busy);
            item.addProperty("multiple", state.multiple);
            if (state.multiple) {
                JsonArray value = new JsonArray();
                for (String selected : state.checked) value.add(selected);
                item.add("value", value);
            } else {
                item.addProperty("value", state.textValue);
            }
            JsonArray choices = new JsonArray();
            for (Choice choice : state.choices) {
                JsonObject option = new JsonObject();
                option.addProperty("value", choice.value);
                option.addProperty("label", choice.label);
                choices.add(option);
            }
            item.add("choices", choices);
            if (state.error != null) {
                JsonObject error = new JsonObject();
                error.addProperty("code", state.error.code);
                error.addProperty("count", state.error.count);
                error.addProperty("message", state.error.message);
                item.add("error", error);
            }
            inputArray.add(item);
        }
        out.add("inputs", inputArray);
        JsonArray buttonArray = new JsonArray();
        for (ButtonSpec button : buttons) {
            JsonObject item = new JsonObject();
            item.addProperty("id", button.id);
            item.addProperty("label", button.label);
            item.addProperty("enabled", button.enabled && !busy);
            buttonArray.add(item);
        }
        out.add("buttons", buttonArray);
        return out;
    }

    private static final class Completion {
        boolean present;
        String value;
        Throwable error;
        CompletableFuture<String> cancelAction;
    }

    private static final class Choice {
        final String value;
        final String label;

        Choice(String value, String label) {
            this.value = value;
            this.label = label;
        }
    }

    private static final class InputError {
        final String code;
        final int count;
        final String message;

        InputError(String code, int count, String message) {
            this.code = code;
            this.count = count;
            this.message = message;
        }
    }

    private static final class InputState {
        final String name;
        final String type;
        final String label;
        final String helperText;
        final boolean required;
        final int min;
        final int max;
        final List<Choice> choices;
        final boolean multiple;
        boolean enabled;
        String textValue = "";
        List<String> checked = new ArrayList<>();
        InputError error;

        InputState(String name, String type, String label, String helperText, boolean required,
                   int min, int max, List<Choice> choices, boolean multiple, boolean enabled) {
            this.name = name;
            this.type = type;
            this.label = label;
            this.helperText = helperText;
            this.required = required;
            this.min = min;
            this.max = max;
            this.choices = choices;
            this.multiple = multiple;
            this.enabled = enabled;
        }
    }

    private static final class ButtonSpec {
        final String id;
        final String label;
        final boolean close;
        final Set<String> fields;
        boolean enabled;

        ButtonSpec(String id, String label, boolean close, Set<String> fields, boolean enabled) {
            this.id = id;
            this.label = label;
            this.close = close;
            this.fields = fields;
            this.enabled = enabled;
        }
    }
}
