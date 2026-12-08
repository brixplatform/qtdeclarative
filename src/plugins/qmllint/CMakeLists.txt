# Copyright (C) 2022 The Qt Company Ltd.
# SPDX-License-Identifier: BSD-3-Clause

# Neither plugin links QtQuick: they read its types from qmltypes at run time.
# A standalone server built without QtQuick (Brix's static qmlls) keeps them.
if (TARGET Qt::Quick OR QT_QMLLS_STANDALONE_PLUGINS)
    add_subdirectory(quick)
endif()
add_subdirectory(qds)
