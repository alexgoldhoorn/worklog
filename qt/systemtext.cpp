#include "systemtext.h"

SystemText::SystemText(QObject *parent) : QObject(parent) {}

#ifdef Q_OS_ANDROID
#include <QCoreApplication>
#include <QJniObject>

double SystemText::fontScale() const
{
    const QJniObject context = QNativeInterface::QAndroidApplication::context();
    if (!context.isValid())
        return 1.0;
    const QJniObject resources = context.callObjectMethod("getResources", "()Landroid/content/res/Resources;");
    if (!resources.isValid())
        return 1.0;
    const QJniObject config = resources.callObjectMethod("getConfiguration", "()Landroid/content/res/Configuration;");
    if (!config.isValid())
        return 1.0;
    const jfloat scale = config.getField<jfloat>("fontScale");
    return scale > 0 ? double(scale) : 1.0;
}

#else

double SystemText::fontScale() const
{
    return 1.0;
}

#endif
