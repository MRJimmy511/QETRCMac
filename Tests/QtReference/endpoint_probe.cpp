// Test harness only: real frozen Diagram/Train/TrackDiagramData implementations.
// No replacement parsing, endpoint predicate or event classification algorithm.
#include <QApplication>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTextStream>
#include <set>
#include "data/diagram/diagram.h"
#include "data/train/train.h"
#include "data/rail/railway.h"
#include "data/rail/trackdiagramdata.h"

int main(int argc, char **argv) {
    QApplication app(argc, argv);
    if (argc != 2) return 2;
    QFile input(QString::fromLocal8Bit(argv[1]));
    if (!input.open(QIODevice::ReadOnly)) return 3;
    QJsonParseError error;
    auto json = QJsonDocument::fromJson(input.readAll(), &error);
    if (error.error != QJsonParseError::NoError || !json.isObject()) return 4;
    Diagram diagram;
    if (!diagram.fromJson(json.object())) return 5;
    QJsonArray trains;
    for (const auto &train : diagram.trains()) {
        trains.append(QJsonObject{
            {"number", train->trainName().full()},
            {"starting", train->starting().toSingleLiteral()},
            {"terminal", train->terminal().toSingleLiteral()},
            {"hasStartingTime", train->hasStartingTime()},
            {"hasTerminalTime", train->hasTerminalTime()}
        });
    }
    QJsonArray stations;
    for (const auto &rail : diagram.railways()) {
        for (const auto &station : rail->stations()) {
            const auto settled = diagram.stationTrainsSettled(rail, station);
            TrackDiagramData tracks(diagram.options(), settled, {});
            QJsonArray items;
            std::set<const TrackItem*> seen;
            for (const auto &track : tracks.getTrackOrder()) {
                for (const auto &occupancy : *track) {
                    auto item = occupancy.item;
                    if (!seen.insert(item.get()).second) continue;
                    items.append(QJsonObject{{"train", item->title}, {"type", static_cast<int>(item->type)}, {"typeName", item->typeString()}});
                }
            }
            stations.append(QJsonObject{{"station", station->name.toSingleLiteral()}, {"items", items}});
        }
    }
    QTextStream(stdout) << QJsonDocument(QJsonObject{
        {"trains", trains}, {"stations", stations},
        {"qtSavedTrains", diagram.trainCollection().toJson().value("trains")}
    }).toJson(QJsonDocument::Indented);
    return 0;
}
