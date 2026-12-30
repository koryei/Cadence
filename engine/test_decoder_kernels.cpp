// The CPU side of test_decoder_kernels.py, which explains what this proves.
//
// A GPU runs a kernel on many threads at once, and some instructions make them wait for each other.
// Here each GPU thread is a small task with its own stack. When it reaches such an instruction, it
// hands over to the next task, so that all of them arrive before any of them goes on.
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <functional>
#include <limits>
#include <random>
#include <vector>
#ifndef __x86_64__
#error "This test switches tasks with a few lines of x86-64 assembly. Run it on such a computer."
#endif

typedef unsigned int uint;
typedef unsigned long ulong;
typedef _Float16 half;

// The parts of the Metal language that the kernels use.
#define device
#define constant const
#define thread
#define threadgroup
#define kernel static
#define UR
static const float NEG = -1e30f;
static const uint FC_BIAS = 0, FC_GELU = 0;
template <typename T> struct vec4 {
  T x, y, z, w;
  vec4() = default;
  vec4(T a, T b, T c, T d) : x(a), y(b), z(c), w(d) {}
  template <typename U> explicit vec4(const vec4<U> &o) : x(o.x), y(o.y), z(o.z), w(o.w) {}
};
typedef vec4<float> float4;
typedef vec4<float> packed_float4;
typedef vec4<half> packed_half4;
typedef vec4<uint> uint4;
static float dot(float4 a, float4 b) { return a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w; }
static float gelu(float x) { return x; } // never reached: FC_GELU is 0
using std::max;
using std::min;
namespace precise { using std::exp; using std::log; }
enum class mem_flags { mem_threadgroup };

const uint LANES = 32, MAX_THREADS = 1024, STACK = 32768 + 1088; // not a power of two, or all stacks compete for the same cache lines
static uint n_threads, n_groups, current;
// Two copies that take turns, so that a new value cannot overwrite one that others still have to read.
static float shared_f[2][MAX_THREADS];
static uint shared_u[2][MAX_THREADS];
static bool turn[MAX_THREADS];
static std::function<void(uint, uint)> body;
alignas(64) static char stacks[MAX_THREADS][STACK];
static void *resume[MAX_THREADS], *home; // where each task, and the caller, left off

// Saves the registers a function must keep, then goes on with another stack. The usual ways to do
// this in C (setjmp, ucontext) are so slow that the test would take many minutes.
extern "C" void change_stack(void **from, void *to);
asm(R"(
change_stack:
  push %rbx; push %rbp; push %r12; push %r13; push %r14; push %r15
  mov %rsp, (%rdi)
  mov %rsi, %rsp
  pop %r15; pop %r14; pop %r13; pop %r12; pop %rbp; pop %rbx
  ret
)");

// Every task calls this equally often, so one round trip means that all have arrived.
static void wait_for_all() {
  const uint me = current;
  current = me + 1 < n_threads ? me + 1 : 0;
  change_stack(&resume[me], resume[current]);
}
static void task() {
  for (uint group = 0; group < n_groups; group++) {
    body(group, current);
    wait_for_all();
  }
  change_stack(&resume[current], home); // task 0 is here first, after all others finished their groups
}
// Runs one threadgroup after the other. f gets the threadgroup and the thread in it.
static void dispatch(uint groups, uint threads, std::function<void(uint, uint)> f) {
  n_groups = groups;
  n_threads = threads;
  body = std::move(f);
  for (uint t = 0; t < threads; t++) {
    void **top = (void **)(stacks[t] + STACK - 64);
    top[0] = (void *)task;
    resume[t] = top - 6; // six registers, whose first values do not matter
  }
  current = 0;
  change_stack(&home, resume[0]);
}

static void threadgroup_barrier(mem_flags) { wait_for_all(); }
static float simd_sum(float v) {
  float *shared = shared_f[turn[current] ^= 1];
  shared[current] = v;
  wait_for_all();
  // Lane 0 always goes on first. It adds once for all lanes and leaves the sum in its own place.
  const uint first = current / LANES * LANES;
  for (uint i = 1; current == first && i < LANES; i++) shared[first] += shared[first + i];
  return shared[first];
}
// Lanes past the end get a value Metal leaves undefined. The worst choice would be a winning one, and
// `best_of` reads lane 0 only, which never looks past the end.
template <typename T> static T shuffle_down(T v, uint by, T (&copies)[2][MAX_THREADS], T undefined) {
  T *shared = copies[turn[current] ^= 1];
  shared[current] = v;
  wait_for_all();
  return current % LANES + by < LANES ? shared[current + by] : undefined;
}
static float simd_shuffle_down(float v, uint by) { return shuffle_down(v, by, shared_f, NEG); }
static uint simd_shuffle_down(uint v, uint by) { return shuffle_down(v, by, shared_u, 0xffffffffu); }

#include "kernels.inc"

const uint EOT = 50256, SOT = 50257, NO_SPEECH = 50361, TS_BEGIN = 50363, N_VOCAB = 51864, SAMPLE_LEN = 224;
static const uint SUPPRESS[] = {
#include "suppressed.inc"
};

#define CHECK(ok, what) \
  do { if (!(ok)) { fprintf(stderr, "window %u, step %u: %s differs\n", window, step, what); exit(1); } } while (0)

// The rules as the CPU applies them: `next_ranges` in token_rules.blood. Change both together.
static uint4 next_ranges(const std::vector<uint> &t) {
  const size_t n = t.size();
  if (!n) return {0, 0, TS_BEGIN, TS_BEGIN + 51};
  const uint last = t[n - 1];
  if (last >= TS_BEGIN) {
    if (n == 1 || t[n - 2] >= TS_BEGIN) return {0, TS_BEGIN, 0, 0};
    return {EOT, TS_BEGIN, last, N_VOCAB};
  }
  uint lo = TS_BEGIN;
  for (uint x : t) if (x >= TS_BEGIN) lo = x + 1;
  return {0, TS_BEGIN, lo, N_VOCAB};
}

// One threadgroup of 1024 threads per row: what `Decoder.step` dispatches.
static PickOut pick_one(const std::vector<float> &scores, const uint4 &ranges, const uint *mask, bool first) {
  PickOut out;
  memset(&out, 0, sizeof out);
  const PickParams p = {N_VOCAB, 1, first, NO_SPEECH};
  dispatch(1, 1024, [&](uint, uint t) { pick(scores.data(), &ranges, mask, &out, p, 0, t, 1024, t / LANES, 1024 / LANES, t % LANES); });
  return out;
}

// Stands in for the logits of a step. Coarse values, so that equal scores happen and the rule for
// ties is tested too. One timestamp and the end token are pushed up, so that windows look like speech.
static void scores_for(std::vector<float> &s, std::mt19937 &random, uint window) {
  std::normal_distribution<float> normal;
  for (float &v : s) v = std::round(normal(random) * 4) / 4;
  s[TS_BEGIN + 1 + random() % 51] += 6;
  s[EOT] += window % 18 == 0 ? -100 : 5; // one in 18 never ends by itself
}

int main(int, char **argv) {
  const uint job = atoi(argv[1]), windows = atoi(argv[2]), jobs = atoi(argv[3]);
  std::vector<uint> mask(1621, 0);
  for (uint id : SUPPRESS) mask[id / 32] |= 1u << (id % 32);
  uint steps = 0, pairs = 0, closed = 0, ties = 0, ended = 0, limited = 0, timestamps = 0, windows_done = 0;
  std::vector<float> scores(N_VOCAB);
  std::vector<uint> tokens;
  PickOut picks[SAMPLE_LEN];
  for (uint window = job; window < windows; window += jobs) {
    std::mt19937 random(window + 1);
    tokens.clear();
    uint token = SOT, pos = 0, len = 1;
    uint4 ranges = next_ranges(tokens);
    RuleState state = {TS_BEGIN, TS_BEGIN};
    for (uint step = 0; step < SAMPLE_LEN; step++) {
      // `advance` of the step before must have prepared exactly what the CPU rules would have.
      const uint4 expected = next_ranges(tokens);
      CHECK(!memcmp(&expected, &ranges, 16), "what the rules allow");
      CHECK(token == (step ? tokens.back() : SOT) && pos == step && len == step + 1, "the next input");
      scores_for(scores, random, window);

      const PickOut chosen = pick_one(scores, ranges, mask.data(), step == 0);
      const AdvanceParams p = {step, EOT, TS_BEGIN, N_VOCAB};
      advance(chosen, picks, token, pos, len, ranges, state, p);
      CHECK(!memcmp(&picks[step], &chosen, 16), "the stored pick");

      steps++;
      pairs += expected.x == EOT;
      closed += expected.x == 0 && expected.y == TS_BEGIN; // only text, so a timestamp came before
      timestamps += chosen.token >= TS_BEGIN;
      for (uint v = chosen.token + 1; v < N_VOCAB; v++)
        if (scores[v] == scores[chosen.token] && !((mask[v / 32] >> (v % 32)) & 1)) { ties++; break; }
      if (chosen.token == EOT) { ended++; break; }
      tokens.push_back(chosen.token);
    }
    limited += tokens.size() == SAMPLE_LEN;
    windows_done++;
  }
  printf("windows: %u\nsteps: %u\ntimestamps chosen: %u\nsteps after a closing timestamp: %u\n"
         "steps after a pair: %u\nsteps with a tie for the best score: %u\n"
         "windows that ended: %u\nwindows at the token limit: %u\n",
         windows_done, steps, timestamps, closed, pairs, ties, ended, limited);
}
