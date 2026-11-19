#include <QCoreApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <iostream>
#include <iterator>
#include "data/common/traintime.h"
#include "util/utilfunc.h"

// Exercise the frozen TrainTime implementation. Invalid periods are never
// passed to refineHour: modulo zero is undefined in the upstream code.
int main(int argc, char **argv) {
    QCoreApplication app(argc, argv);
    const std::string bytes(std::istreambuf_iterator<char>(std::cin), {});
    const auto cases = QJsonDocument::fromJson(QByteArray::fromStdString(bytes)).array();
    QJsonArray results;
    for (const auto &entry : cases) {
        const auto input = entry.toObject();
        const auto left = input.contains("left")
            ? TrainTime::fromString(input.value("left").toString()) : TrainTime{};
        const auto right = input.contains("right")
            ? TrainTime::fromString(input.value("right").toString()) : TrainTime{};
        const int hours = input.value("period_hours").toInt(24);
        QJsonObject result{
            {"left_seconds", left.secondsSinceStart()},
            {"left_null", left.isNull()},
            {"left_hms", left.toString(TrainTime::HMS)},
            {"right_seconds", right.secondsSinceStart()},
            {"right_null", right.isNull()},
            {"right_hms", right.toString(TrainTime::HMS)},
            {"left_valid", left.isValid(hours)}
        };
        if (!left.isNull() && !right.isNull()) {
            result.insert("signed", left.secsTo(right));
            result.insert("forward_once", qeutil::secsTo(left, right, hours));
            const int cycles = input.value("additional_periods").toInt(0);
            result.insert("strict", qeutil::secsToStrict(left, right, cycles, hours));
        }
        if (!left.isNull() && hours > 0 && input.contains("offset_seconds")) {
            const int offset = input.value("offset_seconds").toInt();
            result.insert("wrapped", left.addSecs(offset, hours).secondsSinceStart());
            result.insert("unrefined", left.addSecsUnrefined(offset).secondsSinceStart());
        }
        results.append(result);
    }
    std::cout << QJsonDocument(results).toJson(QJsonDocument::Compact).toStdString();
}
