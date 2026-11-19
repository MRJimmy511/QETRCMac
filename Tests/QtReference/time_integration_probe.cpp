// Calls frozen Diagram, Train, TrainStation and qeutil implementations.
#include <QApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <iostream>
#include <iterator>
#include "data/diagram/diagram.h"
#include "data/train/train.h"
#include "util/utilfunc.h"

int main(int argc, char **argv) {
    QApplication app(argc, argv);
    const std::string bytes(std::istreambuf_iterator<char>(std::cin), {});
    QJsonParseError error;
    auto input = QJsonDocument::fromJson(QByteArray::fromStdString(bytes), &error).object();
    if (error.error != QJsonParseError::NoError) return 2;
    Diagram diagram;
    if (!diagram.fromJson(input.value("document").toObject())) return 3;
    if (input.value("exchange").toBool()) {
        if (diagram.trains().size() < 2) return 4;
        auto a = diagram.trains()[0], b = diagram.trains()[1];
        if (a->empty() || b->empty()) return 5;
        a->intervalExchange(*b, a->timetable().begin(), std::prev(a->timetable().end()),
            b->timetable().begin(), std::prev(b->timetable().end()),
            input.value("include_start").toBool(true), input.value("include_end").toBool(true));
    }
    QJsonArray trains;
    const auto hours = diagram.options().period_hours;
    for (const auto &train : diagram.trains()) {
        QJsonArray stops, intervals;
        const TrainStation *previous = nullptr;
        for (const auto &stop : train->timetable()) {
            QJsonObject row{{"arrival", stop.arrive.secondsSinceStart()}, {"departure", stop.depart.secondsSinceStart()},
                {"arrival_null", stop.arrive.isNull()}, {"departure_null", stop.depart.isNull()},
                {"stopped", stop.isStopped()}};
            if (stop.arrive.isValid(hours) && stop.depart.isValid(hours)) row.insert("stop_seconds", stop.stopSec(hours));
            stops.append(row);
            if (previous && previous->depart.isValid(hours) && stop.arrive.isValid(hours)) {
                intervals.append(qeutil::secsTo(previous->depart, stop.arrive, hours));
            }
            previous = &stop;
        }
        trains.append(QJsonObject{{"stops", stops}, {"intervals", intervals}});
    }
    std::cout << QJsonDocument(QJsonObject{{"trains", trains}, {"saved", diagram.toJson()}})
        .toJson(QJsonDocument::Compact).toStdString();
}
