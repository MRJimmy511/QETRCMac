#include <QCoreApplication>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonParseError>
#include <cstdio>
#include "data/train/typemanager.h"
#include "data/train/trainpassenger.h"
#include "data/train/traintype.h"

// Uses the unmodified upstream TypeManager. This is NOT a full Diagram loader.
// SystemJson writes next to this executable: build it in a dedicated temp dir.
int main(int argc, char** argv) {
    QCoreApplication app(argc, argv);
    QFile input;
    if (!input.open(stdin, QIODevice::ReadOnly)) return 2;
    QJsonParseError error;
    const auto document = QJsonDocument::fromJson(input.readAll(), &error);
    if (error.error != QJsonParseError::NoError || !document.isObject()) return 3;
    auto root = document.object();
    if (!root.value("config").isObject()) return 4;
    TypeManager defaults;
    // Independent global defaults: do not prefill the sparse document itself.
    defaults.readForDefault(argc > 1 ? QJsonDocument::fromJson(argv[1]).object() : QJsonObject{});
    TypeManager manager;
    // Same boundary as TrainCollection::fromJson.
    manager.readForDiagram(root.value("config").toObject(), defaults);
    auto config = root.value("config").toObject();
    manager.toJson(config);
    root.insert("config", config);
    QJsonObject resolved;
    for (auto it = manager.types().cbegin(); it != manager.types().cend(); ++it) {
        const auto& pen = it.value()->pen();
        resolved.insert(it.key(), QJsonArray{pen.color().name(), static_cast<int>(pen.style()), pen.widthF(), it.value()->isPassenger()});
    }
    const QJsonObject result{
        {"document", root},
        {"resolved_styles", resolved},
        {"passenger_values", QJsonArray{static_cast<int>(TrainPassenger::False),
                                       static_cast<int>(TrainPassenger::Auto),
                                       static_cast<int>(TrainPassenger::True)}}
    };
    const auto output = QJsonDocument(result).toJson(QJsonDocument::Compact);
    return std::fwrite(output.constData(), 1, output.size(), stdout) == static_cast<size_t>(output.size()) ? 0 : 5;
}
