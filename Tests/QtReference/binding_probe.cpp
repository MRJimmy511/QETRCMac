// S4 reference harness: the binding algorithms are the frozen official classes.
#include <QApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <iostream>
#include <iterator>
#include "data/diagram/diagram.h"
#include "data/diagram/trainadapter.h"
#include "data/diagram/trainline.h"
#include "data/train/train.h"
#include "data/rail/railway.h"
#include "data/trainpath/pathadapter.h"

static QJsonArray messages;
static void capture(QtMsgType type, const QMessageLogContext&, const QString& message) {
    messages.append(QJsonObject{{"type", int(type)}, {"message", message}});
}

int main(int argc, char** argv) {
    QApplication app(argc, argv);
    qInstallMessageHandler(capture);
    const std::string bytes(std::istreambuf_iterator<char>(std::cin), {});
    QJsonParseError error;
    const auto parsed = QJsonDocument::fromJson(QByteArray::fromStdString(bytes), &error);
    if (error.error != QJsonParseError::NoError || !parsed.isObject()) return 2;
    const auto input = parsed.object();
    Diagram diagram;
    if (!diagram.fromJson(input.contains("document") ? input.value("document").toObject() : input)) return 3;
    // Runtime association order is observable in Qt and differs from the
    // document-collection order reconstructed by JSON loading. These optional
    // operations call the actual data APIs used by the official commands; they
    // are not a GUI command simulation and do not replace QUndoCommand tests.
    bool mutated = false;
    const int selected_train = input.value("train_index").toInt(0);
    for (const auto& field : {"assign_path_order", "remove_path_order", "reassign_path_order"}) {
        if (!input.contains(field)) continue;
        if (!input.value(field).isArray() || selected_train < 0 || selected_train >= diagram.trains().size()) return 4;
        const auto train = diagram.trains().at(selected_train);
        for (const auto& value : input.value(field).toArray()) {
            if (!value.isDouble() || value.toDouble() != value.toInt(-1)) return 4;
            const int index = value.toInt(-1);
            if (index < 0 || index >= diagram.pathCollection().size()) return 4;
            auto* path = diagram.pathCollection().at(index);
            if (QString::fromLatin1(field) == "remove_path_order") path->removeTrainFromBack(train);
            else path->addTrain(train);
            mutated = true;
        }
    }
    if (mutated) {
        const auto train = diagram.trains().at(selected_train);
        // Clear both adapter collections even when the last path was removed.
        // applyBindOn alone rebuilds automatic adapters but leaves the previous
        // PathAdapters stale; their indices must not refer to an empty paths().
        train->bindWithPath();
        if (train->paths().empty()) diagram.applyBindOn(train);
    }
    QJsonArray trains, paths;
    auto railIndex = [&](const std::shared_ptr<Railway>& rail) {
        return diagram.railways().indexOf(rail);
    };
    auto pathIndex = [&](const TrainPath* path) {
        return diagram.pathCollection().pathIndex(path);
    };
    for (int ti = 0; ti < diagram.trains().size(); ++ti) {
        const auto train = diagram.trains().at(ti);
        auto station = [&](const AdapterStation& st, const std::shared_ptr<Railway>& rail) {
            return QJsonObject{{"timetable_index", int(std::distance(train->timetable().begin(), st.trainStation))},
                {"rail_station_index", rail->stations().indexOf(st.railStation.lock())},
                {"train_station", st.trainStation->name.toSingleLiteral()},
                {"rail_station", st.railStation.lock()->name.toSingleLiteral()}};
        };
        auto line = [&](const std::shared_ptr<TrainLine>& ln) {
            QJsonArray stations;
            for (const auto& st : ln->stations()) stations.append(station(st, ln->adapter().railway()));
            return QJsonObject{{"direction", int(ln->dir())}, {"start_label", ln->startLabel()},
                {"end_label", ln->endLabel()}, {"stations", stations}};
        };
        QJsonArray adapters, assigned, pathAdapters;
        for (const auto* path : train->paths()) assigned.append(pathIndex(path));
        for (const auto& adapter : train->adapters()) {
            QJsonArray lines;
            for (const auto& ln : adapter->lines()) lines.append(line(ln));
            adapters.append(QJsonObject{{"railway_index", railIndex(adapter->railway())}, {"lines", lines}});
        }
        for (size_t pi = 0; pi < train->pathAdapters().size(); ++pi) {
            const auto& pa = train->pathAdapters().at(pi);
            const auto* path = train->paths().at(pi);
            QJsonArray segments;
            for (const auto& seg : pa.segments()) {
                auto rail = path->segments().at(seg.segIndex()).railway.lock();
                QJsonObject row{{"segment_index", seg.segIndex()}, {"kind", int(seg.type())},
                    {"railway_index", railIndex(rail)}};
                if (seg.type() == PathSegAdapter::NormalBind) row.insert("line", line(seg.line()));
                else if (seg.type() == PathSegAdapter::SingleBind) row.insert("station", station(*seg.singleAdapterStation(), rail));
                segments.append(row);
            }
            pathAdapters.append(QJsonObject{{"path_index", pathIndex(path)}, {"valid", pa.isValid()}, {"segments", segments}});
        }
        trains.append(QJsonObject{{"train_index", ti}, {"number", train->trainName().full()},
            {"assigned_paths", assigned}, {"adapters", adapters}, {"path_adapters", pathAdapters}});
    }
    for (int pi = 0; pi < diagram.pathCollection().size(); ++pi) {
        const auto* path = diagram.pathCollection().at(pi);
        QJsonArray members;
        for (const auto& weak : path->trains()) members.append(diagram.trains().indexOf(weak.lock()));
        paths.append(QJsonObject{{"path_index", pi}, {"valid", path->valid()}, {"members", members}, {"saved", path->toJson()}});
    }
    std::cout << QJsonDocument(QJsonObject{{"trains", trains}, {"paths", paths}, {"messages", messages},
        {"saved", diagram.toJson()}}).toJson(QJsonDocument::Compact).toStdString();
}
