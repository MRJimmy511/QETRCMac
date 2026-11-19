// Actual frozen TrainItem scene objects. No reference geometry is reimplemented.
#include <QApplication>
#include <QGraphicsScene>
#include <QGraphicsPathItem>
#include <QGraphicsItemGroup>
#include <QGraphicsSimpleTextItem>
#include <QJsonDocument>
#include <QJsonArray>
#include <QJsonObject>
#include <QImage>
#include <QFile>
#include <QFontInfo>
#ifdef S6_WIDGET
#include "kernel/diagramwidget.h"
#endif
#include <QPainter>
#include <QTextLayout>
#include <QGlyphRun>
#include <QPdfWriter>
#include <QPageSize>
#include <QKeySequence>
#include <iostream>
#include <iterator>
#include <set>
#include "data/diagram/diagram.h"
#include "data/diagram/trainadapter.h"
#include "data/diagram/trainline.h"
#include "data/trainpath/pathadapter.h"
#include "data/rail/railway.h"
#include "data/rail/railstation.h"
#include "kernel/trainitem.h"
#include "kernel/paintstationpointitem.h"

static QJsonArray pathJSON(const QPainterPath& path) {
    QJsonArray result;
    for (int i=0;i<path.elementCount();++i) {
        auto e=path.elementAt(i);
        result.append(QJsonObject{{"type",int(e.type)},{"x",e.x},{"y",e.y}});
    }
    return result;
}
int main(int argc,char** argv) {
    QApplication app(argc,argv);
    std::string bytes(std::istreambuf_iterator<char>(std::cin),{});
    QJsonParseError error;
    auto request=QJsonDocument::fromJson(QByteArray::fromStdString(bytes),&error).object();
    if(error.error!=QJsonParseError::NoError) return 2;
    Diagram diagram;
    // MainWindow initializes defaults before loading a document. A bare
    // Diagram leaves TypeManager without the app's built-ins and is not a
    // valid reference for inherited pens. Exercise the actual official
    // missing-config fallback, without reading installation/user preferences.
    const QString defaultsName="S6_frozen_builtin_reference_no_external_config.json";
    if(QFile::exists(QCoreApplication::applicationDirPath()+"/"+defaultsName))return 7;
    diagram.readDefaultConfigs(defaultsName);
    if(!diagram.fromJson(request.value("document").toObject())) return 3;
    if(diagram.options().period_hours<=0) return 4;
    if(diagram.pages().empty()) diagram.pages().append(std::make_shared<DiagramPage>(diagram.config(),diagram.railways(),"Reference default page"));
    auto page=diagram.pages().at(request.value("page").toInt());
    const auto& cfg=page->config();
    // Isolate potentially non-progressing official label layouts in the caller;
    // no values are repaired here and the official source remains unmodified.
#ifdef S6_WIDGET
    // Reference-safety boundary, NOT a replacement Qt renderer: with no
    // railways setHLines never initializes DiagramWidget::nowItem, whereas
    // paintGraph -> updateTimeAxis/DistanceAxis dereferences it. Preserve the
    // earlier raw signal-11 evidence; do not execute undefined behavior or
    // invent official empty-page geometry here.
    if(page->railwayCount()==0) {
        std::cout<<QJsonDocument(QJsonObject{{"reference_status","unsafe_empty_page"},
            {"official_render_executed",false},{"reason","uninitialized DiagramWidget::nowItem"}}).toJson().constData();
        return 0;
    }
    DiagramWidget widget(diagram,page);
    auto& scene=*widget.scene();
    const int selected=request.value("selected_train").toInt(-1);
    if(selected>=0 && selected<diagram.trains().size()) widget.highlightTrain(diagram.trains().at(selected));

    QJsonArray originalMarginTransforms;
    if(request.value("scope").toString("full_page")=="full_page") {
        // DiagramWidget::paintToFile resets the four margin groups before
        // scene rendering. Public QGraphicsItem transforms reproduce ONLY
        // that file-view normalization; no layout/algorithm is replaced.
        for(auto item:scene.items()) if(auto group=dynamic_cast<QGraphicsItemGroup*>(item)) {
            if(!group->parentItem()) {
                originalMarginTransforms.append(QJsonArray{group->pos().x(),group->pos().y()});
                group->setPos(0,0);
            }
        }
    }

#else
    QGraphicsScene scene;
#endif
    QJsonArray rails,runs;
    double y=cfg.margins.up;
    for(auto rail:page->railways()) {
        rail->calStationYCoeff();
        QJsonArray stations;
        for(auto st:rail->stations()) {
            if(st->y_coeff) stations.append(QJsonObject{{"name",st->name.toSingleLiteral()},
                {"y",y+rail->yValueFromCoeff(*st->y_coeff,cfg)}});
        }
        rails.append(QJsonObject{{"name",rail->name()},{"stations",stations},{"start_y",y}});
        for(int ti=0;ti<diagram.trains().size();++ti) {
            auto train=diagram.trains().at(ti);
            std::set<const TrainLine*> visited;
            auto add=[&](const std::shared_ptr<TrainLine>& line){
                if(!visited.insert(line.get()).second)return;
                #ifdef S6_WIDGET
                auto item=page->getTrainItem(line.get());if(!item)return;
#else
                auto item=new TrainItem(diagram,line,*rail,*page,y);scene.addItem(item);
#endif
                if(request.value("selected_train").toInt(-1)==ti) item->highlight();
                QJsonArray objects;bool primary=true;
                for(auto child:item->childItems()) {
                    if(auto p=dynamic_cast<QGraphicsPathItem*>(child)) {
                        objects.append(QJsonObject{{"kind",primary?"line":"path"},{"elements",pathJSON(p->path())},
                            {"width",p->pen().widthF()},{"style",int(p->pen().style())},{"color",p->pen().color().name(QColor::HexArgb)},
                            {"visible",p->isVisible()},{"z",p->zValue()}});primary=false;
                    } else if(auto t=dynamic_cast<QGraphicsSimpleTextItem*>(child)) {
                        auto b=t->sceneBoundingRect();
                        objects.append(QJsonObject{{"kind","text"},{"text",t->text()},{"font",t->font().toString()},{"resolved_family",QFontInfo(t->font()).family()},{"resolved_pixel_size",QFontInfo(t->font()).pixelSize()},
                            {"x",b.x()},{"y",b.y()},{"width",b.width()},{"height",b.height()},
                            {"z",t->zValue()},{"visible",t->isVisible()}});
                    }
                }
                runs.append(QJsonObject{{"train_index",ti},{"railway",rail->name()},
                    {"direction",int(line->dir())},{"start_label",line->startLabel()},{"end_label",line->endLabel()},
                    {"objects",objects}});
            };
            for(auto adp:train->adapters()) if(adp->railway()==rail) for(auto line:adp->lines()) add(line);
            for(auto& adp:train->pathAdapters()) for(auto& seg:adp.segments())
                if(seg.type()==PathSegAdapter::NormalBind && seg.line()->adapter().railway()==rail) add(seg.line());
        }
        y+=rail->diagramHeight(cfg)+cfg.margins.gap_between_railways;
    }
    double width=cfg.diagramWidth(diagram.options().period_hours)+cfg.totalLeftMargin()+cfg.totalRightMargin();
    double height=y-cfg.margins.gap_between_railways+cfg.margins.down;
#ifdef S6_WIDGET
    width=scene.sceneRect().width();height=scene.sceneRect().height();
#else
    scene.setSceneRect(0,0,width,std::max(height,1.));
#endif
    auto png=request.value("png").toString();
    const double dpr=request.value("raster_dpr").toDouble(1.);
    if(!std::isfinite(dpr)||dpr<=0||dpr>4)return 8;
    if(!png.isEmpty()) {
        QImage image(QSize(int(std::ceil(width*dpr)),int(std::ceil(height*dpr))),QImage::Format_ARGB32_Premultiplied);
        image.setDevicePixelRatio(dpr);
        image.fill(cfg.background_color);QPainter painter(&image);painter.setRenderHint(QPainter::Antialiasing);
        scene.render(&painter,scene.sceneRect(),scene.sceneRect());painter.end();if(!image.save(png))return 5;
    }
    auto pdf=request.value("pdf").toString();
    if(!pdf.isEmpty()) {
        QPdfWriter writer(pdf);writer.setResolution(72);
        writer.setPageSize(QPageSize(QSizeF(width,height),QPageSize::Point));writer.setPageMargins(QMarginsF(0,0,0,0));
        QPainter painter(&writer);scene.render(&painter,scene.sceneRect(),scene.sceneRect());painter.end();
    }
    QJsonArray fontMetrics;
    for(auto value:request.value("font_samples").toArray()) {
        auto sample=value.toObject();QFont font; font.fromString(sample.value("font").toString());
        if(sample.contains("stretch"))font.setStretch(sample.value("stretch").toInt());
        if(sample.contains("spacing"))font.setLetterSpacing(QFont::AbsoluteSpacing,sample.value("spacing").toDouble());
        QGraphicsSimpleTextItem text(sample.value("text").toString());text.setFont(font);auto rect=text.boundingRect();
        QTextLayout layout(text.text(),font);
        layout.beginLayout();layout.createLine();layout.endLayout();
        QJsonArray glyphFonts;
        for (const auto& run:layout.glyphRuns()) {
            const auto raw=run.rawFont();
            glyphFonts.append(QJsonObject{{"family",raw.familyName()},{"style",raw.styleName()},{"pixel_size",raw.pixelSize()}});
        }
        fontMetrics.append(QJsonObject{{"text",text.text()},{"font",font.toString()},{"width",rect.width()},{"height",rect.height()},
            {"resolved_family",QFontInfo(font).family()},{"resolved_pixel_size",QFontInfo(font).pixelSize()},{"glyph_fonts",glyphFonts}});
    }
    QJsonArray sceneObjects;
    for(auto item:scene.items(Qt::AscendingOrder)) {
        QJsonObject row{{"z",item->zValue()},{"visible",item->isVisible()}};
        bool trainOwned=false;
        for(auto parent=item->parentItem();parent;parent=parent->parentItem()) if(dynamic_cast<TrainItem*>(parent)) { trainOwned=true;break; }
        row.insert("train_owned",trainOwned);

        auto point=[](const QPointF& p){return QJsonArray{p.x(),p.y()};};
        if(auto line=dynamic_cast<QGraphicsLineItem*>(item)) {
            row.insert("kind","line");row.insert("from",point(line->mapToScene(line->line().p1())));row.insert("to",point(line->mapToScene(line->line().p2())));
            row.insert("width",line->pen().widthF());row.insert("style",int(line->pen().style()));row.insert("color",line->pen().color().name(QColor::HexArgb));
        } else if(auto rect=dynamic_cast<QGraphicsRectItem*>(item)) {
            auto b=rect->mapRectToScene(rect->rect());row.insert("kind","rect");row.insert("frame",QJsonArray{b.x(),b.y(),b.width(),b.height()});
            row.insert("brush_style",int(rect->brush().style()));row.insert("brush_color",rect->brush().color().name(QColor::HexArgb));
            row.insert("width",rect->pen().widthF());row.insert("color",rect->pen().color().name(QColor::HexArgb));
        } else if(auto text=dynamic_cast<QGraphicsSimpleTextItem*>(item)) {
            auto b=text->sceneBoundingRect();row.insert("kind","text");row.insert("text",text->text());row.insert("frame",QJsonArray{b.x(),b.y(),b.width(),b.height()});
            row.insert("font",text->font().toString());row.insert("resolved_family",QFontInfo(text->font()).family());
        } else if(auto path=dynamic_cast<QGraphicsPathItem*>(item)) {
            row.insert("kind","path");row.insert("elements",pathJSON(path->sceneTransform().map(path->path())));row.insert("color",path->pen().color().name(QColor::HexArgb));
        } else { continue; }
        sceneObjects.append(row);
    }
    QJsonArray hitResults;
    for (const auto& query:request.value("hit_queries").toArray()) {
        const auto pair=query.toArray();
        if(pair.size()!=2)return 6;
        auto* item=scene.itemAt(QPointF(pair[0].toDouble(),pair[1].toDouble()),QTransform());
        std::shared_ptr<Train> owner;
        int kind=-1;
        for(auto* parent=item;parent;parent=parent->parentItem()) {
            if(auto* point=dynamic_cast<PaintStationPointItem*>(parent))kind=int(point->point());
            if(auto* train=dynamic_cast<TrainItem*>(parent))owner=train->train();
        }
        int index=-1;
        for(int i=0;i<diagram.trains().size();++i)if(diagram.trains().at(i)==owner){index=i;break;}
        hitResults.append(QJsonObject{{"train_index",index},{"point_kind",kind}});
    }
    std::cout<<QJsonDocument(QJsonObject{
        {"mac_ctrl_native_shortcut",QKeySequence(Qt::CTRL | Qt::Key_J).toString(QKeySequence::NativeText)},
        {"mac_meta_native_shortcut",QKeySequence(Qt::META | Qt::Key_J).toString(QKeySequence::NativeText)},
        {"qt_mac_dont_swap_ctrl_meta",QCoreApplication::testAttribute(Qt::AA_MacDontSwapCtrlAndMeta)},
        {"raster_dpr",dpr},{"hit_results",hitResults},{"font_metrics",fontMetrics},{"margin_transform_normalization",
#ifdef S6_WIDGET
        originalMarginTransforms
#else
        QJsonArray{}
#endif
        },{"scene_objects",sceneObjects},{"railways",rails},{"runs",runs},{"width",width},{"height",height},
        {"qt_version",qVersion()},{"scene_kind",
#ifdef S6_WIDGET
        "frozen DiagramWidget including grid/TrainItem/forbids"
#else
        "frozen TrainItem objects; no DiagramWidget grid"
#endif
        }}).toJson(QJsonDocument::Compact).toStdString();
}
