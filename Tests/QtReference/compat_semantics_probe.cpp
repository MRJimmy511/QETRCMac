#include <QGuiApplication>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <cstdio>
#include "data/diagram/config.h"
#include "data/train/typemanager.h"
#include "data/train/traintype.h"
#include "data/common/qesystem.h"

// Boundary probe, NOT a Diagram loader or GUI round trip. Calls unmodified
// official Config/TypeManager. The adapters below mirror Diagram::fromJson,
// DiagramPage::fromJson and Train::fromJson (only their config/pen boundaries).
int main(int argc, char** argv) {
    QGuiApplication app(argc, argv);
    QFile input;
    if (!input.open(stdin, QIODevice::ReadOnly)) return 2;
    auto root = QJsonDocument::fromJson(input.readAll()).object();
    SystemJson::get().transparent_config = argc < 2 || QByteArray(argv[1]) != "false";
    TypeManager defaults;
    defaults.initDefaultTypes();
    defaults.setTransparent(false);
    TypeManager manager;
    manager.readForDiagram(root.value("config").toObject(), defaults);
    Config diagram;
    if (!diagram.fromJson(root.value("config").toObject(), false)) diagram = Config{};
    QJsonArray pages;
    for (auto value : root.value("pages").toArray()) {
        Config page;
        if (!page.fromJson(value.toObject().value("config").toObject(), false)) page = diagram;
        pages.append(page.toJson(true));
    }
    QJsonArray trains;
    for (auto value : root.value("trains").toArray()) {
        auto train = value.toObject();
        auto type = manager.findOrCreate(train.value("type").toString());
        QPen pen = type->pen();
        auto ui = train.value("UI").toObject();
        if (!ui.isEmpty()) {
            pen = QPen(QColor(ui.value("Color").toString()),
                ui.value("LineWidth").toDouble(type->pen().widthF()),
                static_cast<Qt::PenStyle>(ui.value("LineStyle").toInt(Qt::SolidLine)));
            if (pen.width() == 0) pen.setWidthF(type->pen().widthF());
        }
        trains.append(QJsonObject{{"type", type->name()}, {"color", pen.color().name()},
            {"width", pen.widthF()}, {"style", int(pen.style())}});
    }
    auto config = root.value("config").toObject();
    manager.toJson(config, true);
    QJsonObject styles;
    for (auto it = manager.types().cbegin(); it != manager.types().cend(); ++it) {
        auto pen = it.value()->pen();
        styles.insert(it.key(), QJsonArray{pen.color().name(), int(pen.style()), pen.widthF()});
    }
    auto result = QJsonDocument(QJsonObject{{"pages", pages}, {"trains", trains},
        {"type_config", config}, {"styles", styles}, {"diagram", diagram.toJson(true)}}).toJson();
    return std::fwrite(result.constData(), 1, result.size(), stdout) == size_t(result.size()) ? 0 : 3;
}
