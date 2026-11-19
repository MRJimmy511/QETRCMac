#include <QCoreApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <iostream>
#include <iterator>
#include "data/diagram/config.h"
#include "data/common/traintime.h"

// Links the unmodified qETRC config.cpp. The input adapter only assigns
// fields needed by these geometry functions, avoiding unrelated app state.
int main(int argc, char** argv) {
    QCoreApplication app(argc, argv);
    const std::string inputBytes(std::istreambuf_iterator<char>(std::cin), {});
    const QJsonObject input = QJsonDocument::fromJson(QByteArray::fromStdString(inputBytes)).object();
    Config config;
    config.margins.fromJson(input.value("margins").toObject());
    config.seconds_per_pix = input.value("seconds_per_pix").toDouble(config.seconds_per_pix);
    config.start_hour = input.value("start_hour").toInt(config.start_hour);
    config.end_hour = input.value("end_hour").toInt(config.end_hour);
    config.show_ruler_bar = input.value("show_ruler_bar").toBool(config.show_ruler_bar);
    config.show_mile_bar = input.value("show_mile_bar").toBool(config.show_mile_bar);
    config.show_count_bar = input.value("show_count_bar").toBool(config.show_count_bar);
    QJsonObject output{
        {"diagram_width", config.diagramWidth(input.value("period_hours").toInt(24))},
        {"left_margin", config.totalLeftMargin()},
        {"right_margin", config.totalRightMargin()},
        {"margins", config.margins.toJson()}
    };
    if (input.contains("train_time")) {
        output.insert("train_time_hms", TrainTime::fromString(input.value("train_time").toString()).toString(TrainTime::HMS));
    }
    if (input.contains("time_from") && input.contains("time_to")) {
        const TrainTime from = TrainTime::fromString(input.value("time_from").toString());
        const TrainTime to = TrainTime::fromString(input.value("time_to").toString());
        output.insert("seconds_to", from.secsTo(to));
    }
    if (input.contains("train_time") && input.contains("shift_minutes")) {
        const TrainTime time = TrainTime::fromString(input.value("train_time").toString());
        output.insert("shifted_time_hms", time.addMins(input.value("shift_minutes").toInt(),
                                                       input.value("period_hours").toInt(24)).toString(TrainTime::HMS));
    }
    std::cout << QJsonDocument(output).toJson(QJsonDocument::Compact).toStdString() << std::endl;
}
