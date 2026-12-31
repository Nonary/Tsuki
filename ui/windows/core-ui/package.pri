# Keep the native launcher sidecar for the explicit Diagnostics opt-out.
# SDK mode renders a checked layout with the host's own compiled controls.
qtPrepareLibExecTool(QMAKE_RCC, rcc, _DEP)
CORE_UI_DIR = $$OUT_PWD/core-plugins
win32:CONFIG(debug, debug|release):CORE_UI_DIR = $$OUT_PWD/debug/core-plugins
win32:CONFIG(release, debug|release):CORE_UI_DIR = $$OUT_PWD/release/core-plugins
macx:app_bundle:CORE_UI_DIR = $$OUT_PWD/$${TARGET}.app/Contents/Resources/core-plugins
CORE_UI_RESOURCES = $$PWD/../ui.qrc
CORE_UI_BINDING = $$PWD/launcher-ui.json
scene.input = CORE_UI_RESOURCES
scene.output = $$CORE_UI_DIR/core.launcher-ui.rcc
scene.commands = $$QMAKE_RCC --binary ${QMAKE_FILE_IN} -o ${QMAKE_FILE_OUT}
scene.depend_command = $$QMAKE_RCC_DEP -list ${QMAKE_FILE_IN}
scene.CONFIG += target_predeps no_link dep_lines add_inputs_as_makefile_deps
binding.input = CORE_UI_BINDING
binding.output = $$CORE_UI_DIR/launcher-ui.json
binding.commands = $$QMAKE_COPY ${QMAKE_FILE_IN} ${QMAKE_FILE_OUT}
binding.CONFIG += target_predeps no_link
QMAKE_EXTRA_COMPILERS += scene binding
