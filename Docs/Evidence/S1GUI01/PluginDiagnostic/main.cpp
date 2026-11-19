#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QPluginLoader>
#include <QLibrary>
#include <QDebug>
#include <QJsonObject>
#include <dirent.h>
#include <cerrno>
int main(int argc, char **argv) {
    QCoreApplication app(argc, argv);
    const QString dir = "/Users/jim/miniconda3/lib/qt6/plugins/platforms";
    qInfo() << "Qt" << qVersion() << "paths" << app.libraryPaths();
    qInfo() << "dir exists" << QDir(dir).exists() << "entries" << QDir(dir).entryList(QDir::Files);
    const QString path = dir + "/libqcocoa.dylib";
    qInfo() << "file exists" << QFileInfo::exists(path) << "isLibrary" << QLibrary::isLibrary(path);
    qInfo() << "file isFile/readable" << QFileInfo(path).isFile() << QFileInfo(path).isReadable();
    qInfo() << "all entries" << QDir(dir).entryList(QDir::AllEntries | QDir::Hidden | QDir::System);
    qInfo() << "temp entries" << QDir("/private/tmp/qetrc-s1gui01.ueDrSq/files").entryList();
    errno = 0;
    DIR *nativeDir = opendir(dir.toUtf8().constData());
    if (nativeDir) {
        while (auto *entry = readdir(nativeDir)) qInfo() << "POSIX" << entry->d_name;
        qInfo() << "readdir errno" << errno;
        closedir(nativeDir);
    } else qInfo() << "opendir errno" << errno;
    QPluginLoader plugin(path);
    qInfo() << "metadata" << plugin.metaData() << "error" << plugin.errorString();
    qInfo() << "load" << plugin.load() << "error" << plugin.errorString();
}
