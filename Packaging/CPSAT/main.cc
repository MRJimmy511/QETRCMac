// Native CP-SAT solver subprocess. Stable protocol: CpModelProto JSON in,
// solver status and integer variable values JSON out. QETRC builds/validates
// timetable semantics; this binary never opens a railway document.
#include <algorithm>
#include <cstdlib>
#include <cstdio>
#include <chrono>
#include <condition_variable>
#include <mutex>
#include <thread>
#include <cmath>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <limits>
#include <sstream>
#include <stdexcept>
#include <string>
#include <string_view>
#include "google/protobuf/util/json_util.h"
#include "ortools/sat/cp_model.pb.h"
#include "ortools/sat/cp_model_solver.h"
#include "ortools/sat/sat_parameters.pb.h"

namespace sat = operations_research::sat;
static std::string quote(std::string_view text) {
  std::ostringstream out; out << '"';
  for (unsigned char c : text) {
    switch(c) {
      case '"': out << "\\\""; break;
      case '\\': out << "\\\\"; break;
      case '\b': out << "\\b"; break;
      case '\f': out << "\\f"; break;
      case '\n': out << "\\n"; break;
      case '\r': out << "\\r"; break;
      case '\t': out << "\\t"; break;
      default:
        if(c < 0x20) out << "\\u" << std::hex << std::setw(4) << std::setfill('0') << int(c) << std::dec;
        else out << static_cast<char>(c);
    }
  }
  out << '"'; return out.str();
}
static void num(double n) {
  if (std::isfinite(n)) std::cout << std::setprecision(17) << n;
  else std::cout << "null";
}
static int fail(std::string_view msg) {
  std::cerr << msg << '\n'; return 2;
}
int main(int argc, char** argv) {
  try {
    std::string input; double seconds=20; int workers=4;
    bool unlimited=false, firstOnly=false;
    for (int i=1; i<argc; ++i) {
      std::string arg=argv[i];
      if (arg=="--version" && argc==2) { std::cout << "qetrc-cpsat-helper protocol=1 ortools=9.15\n"; return 0; }
      if (i+1==argc) return fail("missing argument for " + arg);
      std::string value=argv[++i]; std::size_t end=0;
      if(arg=="--model") input=value;
      else if(arg=="--first" && value=="yes") firstOnly=true;
      else if(arg=="--time") { unlimited=value=="unlimited"; if(unlimited) continue; seconds=std::stod(value,&end); if(end!=value.size()) return fail("invalid --time"); }
      else if(arg=="--workers") {workers=std::stoi(value,&end); if(end!=value.size()) return fail("invalid --workers");}
      else return fail("unknown argument: "+arg);
    }
    if(input.empty() || (!unlimited && (!std::isfinite(seconds) || seconds<=0)) || workers<1 || workers>16)
      return fail("expected --model PATH --time positive-seconds|unlimited --workers [1,16]");
    std::ifstream file(input,std::ios::binary|std::ios::ate);
    if(!file) return fail("cannot open model input");
    const auto size=file.tellg();
    if(size<=0 || size>512ll*1024*1024) return fail("invalid model file size");
    file.seekg(0); std::string contents(static_cast<size_t>(size),'\0');
    if(!file.read(contents.data(),static_cast<std::streamsize>(size))) return fail("cannot read model input");
    sat::CpModelProto model;
    google::protobuf::util::JsonParseOptions opts;opts.ignore_unknown_fields=false;
    const auto parsed=google::protobuf::util::JsonStringToMessage(contents,&model,opts);
    if(!parsed.ok()) return fail(std::string(parsed.message()));
    contents.clear();contents.shrink_to_fit();
    sat::SatParameters params;if(!unlimited) params.set_max_time_in_seconds(seconds);params.set_stop_after_first_solution(firstOnly);params.set_num_search_workers(workers);
    params.set_log_search_progress(false);params.set_max_memory_in_mb(2048);
    // Stop only after an incumbent. Never turn a budget stop into a proof.
    sat::Model context;
    context.Add(sat::NewSatParameters(params));
    using Clock=std::chrono::steady_clock;
    const auto start=Clock::now();
    std::mutex mutex;
    double first=-1, initial=0;
    // Local weighted bounds cannot certify a global timetable gap.
    // Optional single-slot mailbox. stdout remains the final protocol response.
    const char* progress = std::getenv("QETRC_INCUMBENT_FILE");
    auto published = start;
    context.Add(sat::NewFeasibleSolutionObserver([&](const sat::CpSolverResponse& r){
      std::lock_guard lock(mutex);
      if(first<0) {
        first=std::chrono::duration<double>(Clock::now()-start).count();
        initial=r.objective_value();
      } else if (Clock::now()-published < std::chrono::milliseconds(250)) {
        return;
      }
      if (!progress || !*progress) return;
      published=Clock::now();
      const std::string tmp=std::string(progress)+".tmp";
      std::ofstream out(tmp);
      out << R"({"status":"FEASIBLE","values":[)";
      for (int i=0;i<r.solution_size();++i) {
        if (i) out << ',';
        out << '"' << r.solution(i) << '"';
      }
      out << "]}";
      out.close();
      if (out) std::rename(tmp.c_str(),progress);
    }));
    auto answer=sat::SolveCpModel(model,&context);
    const char* reason=firstOnly && first>=0 ? "first" : "solver";
    std::cout << std::setprecision(17);

    if ((answer.status()==sat::OPTIMAL || answer.status()==sat::FEASIBLE) && answer.solution_size()!=model.variables_size()) return fail("invalid solver result length");
    std::cout << "{\"status\":" << quote(sat::CpSolverStatus_Name(answer.status())) << ",\"objective\":";num(answer.objective_value());
    std::cout << ",\"best_bound\":";num(answer.best_objective_bound());
    std::cout << ",\"wall_seconds\":";num(answer.wall_time());
    std::cout << ",\"first_seconds\":";num(first);
    std::cout << ",\"first_objective\":";num(initial);
    std::cout << ",\"stop_reason\":" << quote(reason);
    std::cout << ",\"values\":[";
    if(answer.status()==sat::OPTIMAL || answer.status()==sat::FEASIBLE) {
      for(int i=0;i<answer.solution_size();++i) { if(i) std::cout << ','; std::cout << '"' << answer.solution(i) << '"'; }
    }
    std::cout << "],\"detail\":" << quote(answer.solution_info()) << "}\n";
    return 0;
  } catch(const std::exception& ex) {return fail(ex.what());}
}
