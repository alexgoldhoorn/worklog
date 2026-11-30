#pragma once

#include <QObject>
#include <QtQml/qqmlregistration.h>

// The system's text size setting. Android: Configuration.fontScale (Settings > Display > Font size;
// 1.0 is the default, 1.3 "largest" on most phones), which Qt does not apply to pixel-sized text.
// Elsewhere 1.0: desktop systems scale the whole window instead. Api.fs() multiplies by it.
class SystemText : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit SystemText(QObject *parent = nullptr);

    Q_INVOKABLE double fontScale() const;
};
