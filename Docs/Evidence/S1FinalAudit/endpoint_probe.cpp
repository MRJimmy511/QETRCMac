// Audit-only narrow probe. Links official StationName, not a reimplemented Train.
// The JSON endpoint expression matches Train::fromJson at train.cpp:61-62;
// generalEqual is the actual function used by train.h's station-name predicates.
// This is NOT a full Train/Diagram load or a GUI test.
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QTextStream>
#include "data/common/stationname.h"

int main(int argc, char **argv) {
    QJsonArray results;
    for (int index = 1; index < argc; ++index) {
        QFile file(QString::fromLocal8Bit(argv[index]));
        if (!file.open(QIODevice::ReadOnly)) return 2;
        QJsonParseError error;
        auto document = QJsonDocument::fromJson(file.readAll(), &error);
        if (error.error != QJsonParseError::NoError || !document.isObject()) return 3;
        auto trains = document.object().value("trains").toArray();
        QJsonArray records;
        for (const auto &value : trains) {
            const auto train = value.toObject();
            const auto timetable = train.value("timetable").toArray();
            if (timetable.isEmpty()) continue;
            auto start = StationName::fromSingleLiteral(train.value("sfz").toString());
            auto end = StationName::fromSingleLiteral(train.value("zdz").toString());
            auto first = StationName::fromSingleLiteral(timetable.first().toObject().value("zhanming").toString());
            auto last = StationName::fromSingleLiteral(timetable.last().toObject().value("zhanming").toString());
            records.append(QJsonObject{
                {"checi", train.value("checi")},
                {"sfz_present", train.contains("sfz")}, {"zdz_present", train.contains("zdz")},
                {"qt_endpoint_expression_start", start.toSingleLiteral()},
                {"qt_endpoint_expression_end", end.toSingleLiteral()},
                {"first_station", first.toSingleLiteral()}, {"last_station", last.toSingleLiteral()},
                {"official_start_name_predicate", start.generalEqual(first)},
                {"official_end_name_predicate", end.generalEqual(last)}
            });
        }
        results.append(QJsonObject{{"path", file.fileName()}, {"records", records}});
    }
    QTextStream(stdout) << QJsonDocument(results).toJson(QJsonDocument::Indented);
    return 0;
}
