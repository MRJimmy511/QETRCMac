// Calls unmodified algorithms from frozen official qETRC 1.9.10/R81.
#include <QApplication>
#include <QJsonDocument>
#include <QJsonArray>
#include <QJsonObject>
#include <iostream>
#include <iterator>
#include "data/diagram/diagram.h"
#include "data/diagram/trainadapter.h"
#include "data/diagram/trainline.h"
#include "data/train/train.h"
#include "data/rail/railway.h"
#include "data/rail/railinterval.h"
#include "data/trainpath/pathadapter.h"
#include "data/algo/timetablecorrector.h"
#include "data/calculation/greedypainter.h"
#include "data/train/trainfiltercore.h"
#include "data/train/trainfilterselectorcore.h"
#include "data/rail/ruler.h"

// Read-only filter injection at the existing friend boundary. No QWidget is
// instantiated, no algorithm/storage layout is changed, and no GUI claim is made.
// The real widget performs exactly selector._core = &filter; this harness
// supplies the same pointer so the frozen painter can be called headlessly.
class TrainFilterSelector {
public:
    static TrainFilterSelectorCore forProbe(const TrainFilterCore& filter) {
        TrainFilterSelectorCore selector; selector._core = &filter; return selector;
    }
};

int main(int argc, char** argv) {
    QApplication app(argc, argv);
    std::string bytes(std::istreambuf_iterator<char>(std::cin), {});
    QJsonParseError err;
    auto doc = QJsonDocument::fromJson(QByteArray::fromStdString(bytes), &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject()) return 2;
    auto input = doc.object(); Diagram diagram;
    if (!diagram.fromJson(input.value("document").toObject())) return 3;
    auto op = input.value("operation").toString();
    QJsonObject result;
    const int hours = diagram.options().period_hours;
    if (hours <= 0 || diagram.trains().empty()) return 4;
    auto train = diagram.trains().at(input.value("train_index").toInt());
    if (op == "correct") {
        result["changed"] = TimetableCorrector::autoCorrectSafe(train, hours);
    } else if (op == "interpolate") {
        int count = 0;
        if (train->paths().empty()) {
            for (auto adp : train->adapters()) count += adp->timetableInterpolationSimple(hours);
        } else {
            for (auto& adp : train->pathAdapters()) count += adp.timetableInterpolationSimple(hours);
        }
        result["inserted"] = count;
    } else if (op == "ruler") {
        if (diagram.railways().empty()) return 5;
        auto rail = diagram.railways().at(input.value("railway_index").toInt());
        QVector<std::shared_ptr<RailInterval>> intervals;
        for (auto st : rail->stations()) for (auto dir : {Direction::Down, Direction::Up})
            if (auto interval = st->dirNextInterval(dir)) intervals.append(interval);
        auto report = diagram.rulerFromMultiTrains(rail, intervals, diagram.trains(),
            input.value("average").toBool(false), input.value("default_start").toInt(120),
            input.value("default_stop").toInt(120), input.value("cut_std").toInt(0),
            input.value("cut_seconds").toInt(0), input.value("precision").toInt(1), input.value("cut_count").toInt(1));
        QJsonArray rows;
        for (auto interval : intervals) {
            const auto& r = report.at(interval);
            QJsonArray samples;
            for (auto& [t, sample] : r.raw) samples.append(QJsonObject{{"train",t->trainName().full()}, {"seconds", sample.first}, {"attach",int(sample.second)}});
            rows.append(QJsonObject{{"from", interval->fromStationNameLit()}, {"to",interval->toStationNameLit()},
                {"runtime",r.interval}, {"start",r.start}, {"stop",r.stop}, {"samples",samples}});
        }
        result["intervals"] = rows;
    } else if (op == "axis") {
        if (diagram.railways().empty()) return 11;
        auto rail = diagram.railways().at(input.value("railway_index").toInt());
        QJsonArray events;
        for (auto station : rail->stations()) {
            for (auto event : diagram.stationEvents(rail, station)) {
                events.append(QJsonObject{{"station", station->name.toSingleLiteral()},
                    {"time", event->time.secondsSinceStart()}, {"position", int(event->pos)},
                    {"append", event->hasAppend()}, {"type", int(event->type)}});
            }
        }
        result["events"] = events;
    } else if (op == "greedy") {
        if (diagram.railways().empty()) return 7;
        auto rail = diagram.railways().at(input.value("railway_index").toInt());
        auto ruler = rail->rulerByName(input.value("ruler_name").toString());
        if (!ruler || rail->stations().empty()) return 8;
        TrainFilterCore filter;
        auto selector = TrainFilterSelector::forProbe(filter);
        GreedyPainter painter(diagram, selector);
        painter.setRailway(rail); painter.setRuler(ruler);
        painter.setDir(input.value("up").toBool(false) ? Direction::Up : Direction::Down);
        auto start = rail->stationByName(input.value("start").toString());
        auto end = rail->stationByName(input.value("end").toString());
        auto anchor = rail->stationByName(input.value("anchor").toString());
        if (!start || !end || !anchor) return 9;
        painter.setStart(start); painter.setEnd(end); painter.setAnchor(anchor);
        painter.setLocalStarting(input.value("local_start").toBool(true));
        painter.setLocalTerminal(input.value("local_end").toBool(true));
        painter.setAnchorAsArrive(input.value("anchor_arrival").toBool(false));
        painter.setAnchorTime(TrainTime::fromString(input.value("anchor_time").toString()));
        painter.setMaxBackoffTimes(input.value("max_backoffs").toInt(3));
        for (auto type : TrainGap::allPossibleGaps(true)) painter.constraints()[type] = input.value("gap_seconds").toInt(180);
        std::map<std::shared_ptr<const RailStation>, GreedyPaintStationConfigData> configs;
        for (const auto& entry : input.value("station_configs").toArray()) {
            auto cfg = entry.toObject(); auto station = rail->stationByName(cfg.value("station").toString());
            if (!station) return 10;
            configs[station] = { cfg.value("stop_seconds").toInt(), cfg.value("fixed").toBool(),
                cfg.value("track").toString(), cfg.value("adjust_seconds").toInt() };
        }
        painter.setStationConfigs(configs);
        if (input.value("use_forbids").toBool()) for (auto f : rail->forbids()) painter.usedForbids().push_back(f);
        result["success"] = painter.paint(TrainName("S5-painted"));
        // The GUI assigns the train type after painting; Train::toJson requires
        // it. This metadata adapter does not participate in the paint result.
        painter.train()->setType(diagram.trains().front()->type());
        result["painted"] = painter.train()->toJson();
    } else return 6;
    result["saved"] = diagram.toJson();
    std::cout << QJsonDocument(result).toJson(QJsonDocument::Compact).toStdString();
}
