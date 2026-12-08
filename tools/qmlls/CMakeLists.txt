# Copyright (C) 2022 The Qt Company Ltd.
# SPDX-License-Identifier: BSD-3-Clause

#####################################################################
## qmlls Tool:
#####################################################################

qt_internal_add_app(qmlls
    TARGET_DESCRIPTION "QML Language Server"
    SOURCES
        qmllanguageservertool.cpp
    DEFINES
        QT_USE_QSTRINGBUILDER
    LIBRARIES
        Qt::QmlLSPrivate
)
set_target_properties(qmlls PROPERTIES WIN32_EXECUTABLE FALSE)

# A static standalone server (QT_QMLLS_STANDALONE_PLUGINS) links the plugins a
# shared Qt would load from its plugin directory: the QtQuick completion and
# lint checks, and the Qt Design Studio lint checks.
if(QT_QMLLS_STANDALONE_PLUGINS AND NOT BUILD_SHARED_LIBS)
    # Inside Qt's own build qt_import_plugins has no effect: each plugin's
    # generated _init object registers it; the plugin library itself is linked too.
    target_link_libraries(qmlls PRIVATE
        QmlLSQuickPlugin_init QmlLintQuickPlugin_init QmlLintQdsPlugin_init
        QmlLSQuickPlugin QmlLintQuickPlugin QmlLintQdsPlugin)
endif()
