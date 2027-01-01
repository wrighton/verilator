// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// Code available from: https://verilator.org
//
// This program is free software; you can redistribute it and/or modify it
// under the terms of either the GNU Lesser General Public License Version 3
// or the Perl Artistic License Version 2.0.
// SPDX-FileCopyrightText: 2001-2027 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//=========================================================================
///
/// \file
/// \brief Verilated randomization implementation code
///
/// This file must be compiled and linked against all Verilated objects
/// that use randomization features.
///
/// See the internals documentation docs/internals.rst for details.
///
//=========================================================================

#include "verilated_random.h"

#include <cassert>
#include <cctype>
#include <cmath>
#include <cstring>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <iterator>
#include <numeric>
#include <sstream>
#include <streambuf>
#include <tuple>
#include <unordered_map>

// Diversity: tie each variable, array element, or part of one, to a random target via
//   a boolean assumption literal, then force them with (check-sat-assuming). If
//   UNSAT, (get-unsat-assumptions) names the literals clashing with the feasible
//   hard+soft base; drop one per round and recheck until SAT. Only these private
//   literals are assumed (never user constraints), and assumptions are ephemeral,
//   so hard/soft/randc semantics are untouched and rounds need no push/pop or
//   re-asserting. See solveDiversity.
#define _VL_SOLVER_HASH_LEN 1
static constexpr int diversityMaxChecks = 512;  // Most solver checks to spread one solution
static constexpr int diversityMaxSatisfied = 64;  // Most of them satisfied
// Terms past which spreading also ties the elements of the arrays of the class to values
// their constraints allow (see spread_begin): each conflicting term costs a check, about one
// solve of the constraints
static constexpr size_t diversityLargeTerms = 64;
// Checks of the first round of so many terms past which those not yet kept are tied again
// in chunks of diversityChunkTerms, in a random order, so that a satisfied check per chunk
// keeps the chunks spread so far when the checks run out
static constexpr int diversityChunkAfter = 128;
static constexpr size_t diversityChunkTerms = 256;
// Most terms one solution's spreading ties: each check costs the solver time and memory in the
// terms it ties, which over a large array is many times the solve itself. Past it, a random
// sample of the terms is spread, and the others keep the solution's values.
static constexpr size_t diversityMaxTerms = 4096;
static constexpr uint64_t compositionMaxCells = 1 << 20;  // Ways an exact draw counts, most
// Places per part of a stars and bars draw below which it shuffles them all
static constexpr size_t compositionShuffleParts = 4;
// Of a weighted composition too large to draw exactly (see drawWeightedComposition): the
// passes over its parts making independent draws add up, and the moves of its chain per part
static constexpr int compositionRepairPasses = 4;
static constexpr uint64_t compositionMovesPerPart = 128;
// Of a composition of values of two runs apart (see drawGappedComposition), the sums of ways it
// counts, most, so its tables, of a double each, take at most 64 MiB, as of 4608 values of
// {1 :/ 94, [120:128] :/ 6} summing to 92160, which counts 4332335; and the most it counts a
// value, past which a solve of so few values, each of so many, takes less time
static constexpr uint64_t gappedMaxCells = uint64_t{1} << 23;
static constexpr uint64_t gappedMaxCellsPerValue = uint64_t{1} << 14;

// Whether drawWeightedComposition draws count values totalling total exactly
static bool vl_compositionExact(size_t count, QData total) {
    return total < compositionMaxCells && count * (total + 1) <= compositionMaxCells;
}
static constexpr int diversityWideBits = 64;  // Parts wider than this may stay unsplit
static constexpr int diversitySlotConflicts = 4;  // Elements conflicting to drop a part of all
static constexpr int diversitySlotSamples = 4;  // Elements checked for a part dropped for all
static constexpr int diversitySlotShare = 2;  // Of checks left, 1/this for a part one by one
static constexpr int diversitySlotFew = 128;  // Of its elements, 1/this conflicting one by one
static constexpr int freeDropRounds = 16;  // Unsat cores dropped from free elements, at most
static constexpr int diversityCoreFew = 4;  // Terms of an unsat core picked from as it is
// Elements past which a model's array is read whole, one value, rather than by element
static constexpr int modelWholeRead = 64;
// Elements of an array of arrays in all, and of each of its arrays, from which it is read by
// its arrays whole: below either, the solver's fixed cost of answering an array whole
// outweighs what it saves on its elements
static constexpr int modelByArraysTotal = 1024;
static constexpr int modelByArraysEach = 4;
// Terms of a solve-before layer, before the last, past which its spreading may not end, and past
// which it is not spread (see solvePhaseValues)
static constexpr int diversityLayerTerms = 8;
static constexpr int diversityLayerTermsMax = 16;
// Of a layer whose spreading may not end, the solver work (see solverWork) all its checks may
// take, that one of them may, and their number: one that can be spread takes less, while one
// with few solutions far apart takes many times the solve itself
static constexpr uint64_t diversityLayerWork = 1000000;
static constexpr uint64_t diversityLayerCheckWork = 150000;
static constexpr int diversityLayerChecks = 256;
// Bits past which a product by a literal solves many times slower bit-blasted, with QF_BV,
// than with QF_ABV (see smtBitBlastCostly)
static constexpr size_t bitBlastWidthMax = 64;
// Softs past which their relaxation tries to drop at once those that conflict with the
// constraints and the softs kept (see dropConflicting), rather than each alone in checks
// deep in the scopes kept; the checks it tries that in, two, as each of many softs is of
// a check of all those left, and one that sets aside few rarely is followed by one that
// drops them; and the share, one in so many, of the softs the model leaves found to fit
// after all, past which it stops trying, as then few would be dropped
static constexpr size_t softModelMin = 64;
// The softs of a relaxation whose hard constraints alone take more work than the usual limit
// allows are checked under relaxWorkFactor times that work, at most the solver's largest
// limit (see relaxSoftConstraints)
static constexpr uint64_t relaxWorkFactor = 4;
// A chunk of softs is checked under its relaxation's limit times one per softModelMin softs in
// it, at most relaxChunkCap times (see relaxSoftConstraints)
static constexpr uint64_t relaxChunkCap = 32;
// A soft constraint cut short alone is checked alone in a session built again under
// relaxAloneFactor times the usual limit, at least its relaxation's, at most the solver's
// largest: for z3, a minute or more of a small class's work, where the usual limit is seconds.
// Once one is cut short under it, later ones are checked under the relaxation's limit, so a call
// spends the larger limit without a decision once
static constexpr uint64_t relaxAloneFactor = 16;
static constexpr uint64_t workUnknown = ~0ULL;  // The solver does not report its work
static constexpr int softModelRounds = 2;
static constexpr size_t softModelFitShare = 8;
// Resource limit of each spreading check, in the solver's own units (SMT-LIB 2.6
// :reproducible-resource-limit): diversityCheckLimit, plus diversityCheckLimitSquare times
// n^2, n the number of terms spread (variables and array elements, not bits). It bounds
// work, not time. For z3 the base is 1.9 times the costliest spreading check of the
// randomize tests (2.65M; 5.4M for any check), and a hard check reaches it in one to
// several seconds, depending on the check. Legitimate checks over n elements take up to
// about 5 n^2: 0.5 to 0.6 n^2 spreading n = 4000 to 12000 elements, 5 n^2 refuting every
// element for a random index into n = 1000 to 2000 of them. cvc5's units cost about 3000
// times as much, so there it is effectively no limit.
static constexpr uint64_t diversityCheckLimit = 5000000;
static constexpr uint64_t diversityCheckLimitSquare = 10;
// Resource limit of the check deciding whether a phased solve takes QF_BV (see solvePhases):
// past every check of the randomize tests, which a solve the SMT core finds hard reaches in a
// few seconds
static constexpr uint64_t phasedProbeLimit = 4 * diversityCheckLimit;
// Constraints, hard and soft, from which a phased solve QF_BV may take is probed: fewer solve
// at once with either logic, so keep QF_ABV unprobed
static constexpr size_t phasedProbeMin = 1000;
// Resource limit of each check of UniGen2's cells enumerated with QF_BV (see unigen2): many
// times what any of them takes in the randomize tests, which the cells of a sum of many wide
// terms with their parity constraints take far past, bit-blasted
static constexpr uint64_t samplerBvLimit = diversityCheckLimit / 2;
// The largest limit z3 takes, an unsigned 32-bit option value. From about 20000 terms on,
// the limit is this one, effectively none, as before there were limits.
static constexpr uint64_t diversityCheckLimitMax = 0xffffffffULL;
// Random hashes a solution found again in a fresh session satisfies (see resolveFresh),
// in a check limited to diversityFreshLimit times the spreading checks' limit
static constexpr int diversityFreshHashes = 8;
static constexpr uint64_t diversityFreshLimit = 4;

// Index of the i-th of the elements checked out of n, spread over them
static size_t diversitySample(size_t i, size_t n) {
    const size_t nsamples = std::min<size_t>(diversitySlotSamples, n);
    return (2 * i + 1) * n / (2 * nsamples);
}

// clang-format off
#if defined(__unix__) || defined(__unix) || (defined(__APPLE__) && defined(__MACH__))
# define _VL_SOLVER_PIPE_UNIX  // Allow pipe SMT solving.  Needs fork()
#elif defined(_WIN32) || defined(__MINGW32__)
# define _VL_SOLVER_PIPE_WIN  // Allow pipe SMT solving.  Uses CreateProcess
#endif

#ifdef _VL_SOLVER_PIPE_UNIX
# include <sys/wait.h>
# include <sys/socket.h>
# include <cerrno>
# include <csignal>
# include <fcntl.h>
#endif

#ifdef _VL_SOLVER_PIPE_WIN
// <windows.h> comes from verilatedos.h, with WIN32_LEAN_AND_MEAN and NOMINMAX
# include <fcntl.h>  // _O_BINARY, _O_WRONLY, _O_RDONLY
# include <io.h>  // _open_osfhandle, read, write, close
# include <cstdlib>
# include <cstring>
#endif
// clang-format on

#ifdef _VL_SOLVER_PIPE_WIN
// Quote one argument of a command line, following the MSVCRT parsing rules:
// a backslash is special only before a quote, so double every run of
// backslashes preceding a quote; quote the whole argument if it is empty or
// contains whitespace
static std::string winQuoteArg(const char* const arg) {
    if (VL_UNLIKELY(!*arg)) return "\"\""s;
    if (!strpbrk(arg, " \t\"")) return std::string{arg};
    std::string quoted = "\"";
    unsigned backslashes = 0;
    for (const char* p = arg; *p; ++p) {
        if (*p == '\\') {
            ++backslashes;
        } else if (*p == '"') {
            quoted.append(2 * backslashes + 1, '\\');
            quoted += '"';
            backslashes = 0;
        } else {
            quoted.append(backslashes, '\\');
            quoted += *p;
            backslashes = 0;
        }
    }
    quoted.append(2 * backslashes, '\\');  // Before our closing quote
    quoted += '"';
    return quoted;
}
#endif

class VlRProcess final : private std::streambuf, public std::iostream {
    static constexpr int BUFFER_SIZE = 4096;
    const char* const* m_cmd = nullptr;  // fork() process argv
#ifdef _VL_SOLVER_PIPE_UNIX
    pid_t m_pid = 0;  // fork() process id
#elif defined(_VL_SOLVER_PIPE_WIN)
    HANDLE m_pid = nullptr;  // Child process handle
#else
    int m_pid = 0;  // fork() process id - always zero as disabled
#endif
    bool m_pidExited = true;  // If subprocess has exited and can be opened
    int m_pidStatus = 0;  // fork() process exit status, valid if m_pidExited
    int m_writeFd = -1;  // File descriptor TO subprocess
    int m_readFd = -1;  // File descriptor FROM subprocess
    char m_readBuf[BUFFER_SIZE];
    char m_writeBuf[BUFFER_SIZE];

    bool m_logTried = false;  // Log file name looked up, at the first start
    std::unique_ptr<std::ofstream> m_logfp;  // Log file stream
    uint64_t m_logLastTime = ~0ULL;  // Last timestamp for logfile
    std::string m_logLinePrefix;  // Prefix of the last logged line
    bool m_logLineOpen = false;  // Last logged line has no newline yet
    // Bytes sent to the subprocess, see written(); never reset, also across a respawn, so a
    // count taken before one never matches one after
    uint64_t m_sent = 0;

public:
    typedef std::streambuf::traits_type traits_type;

protected:
    int overflow(int c = traits_type::eof()) override {
        const char c2 = static_cast<char>(c);
        if (pbase() == pptr()) return 0;
        const size_t size = pptr() - pbase();
        log("  ", std::string(pbase(), size));
        // write() may write only part of the buffer
        for (size_t done = 0; done < size;) {
#if defined(_VL_SOLVER_PIPE_UNIX) && defined(MSG_NOSIGNAL)
            const ssize_t n = ::send(m_writeFd, pbase() + done, size - done, MSG_NOSIGNAL);
#elif defined(_VL_SOLVER_PIPE_UNIX) && defined(SO_NOSIGPIPE)
            const ssize_t n = ::send(m_writeFd, pbase() + done, size - done, 0);
#elif defined(_VL_SOLVER_PIPE_UNIX)
            errno = ENOTSUP;
            const ssize_t n = -1;
#else
            const ssize_t n = ::write(m_writeFd, pbase() + done, size - done);
#endif
            if (VL_UNLIKELY(n == -1)) perror("write");
            if (n <= 0) {
                wait_report();
                return traits_type::eof();
            }
            done += n;
        }
        m_sent += size;
        setp(m_writeBuf, m_writeBuf + sizeof(m_writeBuf));
        if (c != traits_type::eof()) sputc(c2);
        return 0;
    }
    int underflow() override {
        sync();
        const ssize_t n = ::read(m_readFd, m_readBuf, sizeof(m_readBuf));
        if (VL_UNLIKELY(n == -1)) perror("read");
        if (n <= 0) {
            wait_report();
            return traits_type::eof();
        }
        log("< ", std::string(m_readBuf, n));
        setg(m_readBuf, m_readBuf, m_readBuf + n);
        return traits_type::to_int_type(m_readBuf[0]);
    }
    int sync() override {
        overflow();
        return 0;
    }

public:
    explicit VlRProcess(const char* const* const cmd = nullptr)
        : std::streambuf{}
        , std::iostream{this}
        , m_cmd{cmd} {
        open(cmd);
    }

    // Bytes written so far, sent or not: it only grows, also across a respawn
    uint64_t written() const { return m_sent + (pptr() - pbase()); }
    // Kill and reap a solver that is still running, so no child is left behind
    void terminate() {
        if (!m_pidExited && m_pid) {
#ifdef _VL_SOLVER_PIPE_UNIX
            ::kill(m_pid, SIGKILL);
            waitpid(m_pid, &m_pidStatus, 0);
#elif defined(_VL_SOLVER_PIPE_WIN)
            TerminateProcess(m_pid, EXIT_FAILURE);
            WaitForSingleObject(m_pid, INFINITE);
            CloseHandle(m_pid);
#endif
        }
        m_pidExited = true;
        m_pid = 0;  // Reaped pid, or null HANDLE
        closeFds();
    }

    // Report the subprocess' nonzero exit status or signal, if any
    void reportFailure(const std::string& reason) const {
        std::stringstream msg;
        msg << "Subprocess command `" << m_cmd[0];
        for (const char* const* arg = m_cmd + 1; *arg; ++arg) msg << ' ' << *arg;
        msg << "' failed: " << reason;
        const std::string str = msg.str();
        VL_WARN_MT("", 0, "VlRProcess", str.c_str());
    }

    void wait_report() {
        if (m_pidExited) return;
        bool reaped = true;
#ifdef _VL_SOLVER_PIPE_UNIX
        const pid_t rc = waitpid(m_pid, &m_pidStatus, WNOHANG);
        if (rc != m_pid) m_pidStatus = 0;
        reaped = rc != 0;  // Zero means still running, so terminate() reaps it
        if (m_pidStatus) {
            std::string reason;
            if (WIFSIGNALED(m_pidStatus)) {
                reason = strsignal(WTERMSIG(m_pidStatus));
                if (WCOREDUMP(m_pidStatus)) reason += " (core dumped)";
            } else if (WIFEXITED(m_pidStatus)) {
                reason = "exit status "s + std::to_string(WEXITSTATUS(m_pidStatus));
            }
            reportFailure(reason);
        }
#elif defined(_VL_SOLVER_PIPE_WIN)
        if (m_pid) {
            if (WaitForSingleObject(m_pid, 0) == WAIT_OBJECT_0) {
                DWORD exitCode = 0;
                GetExitCodeProcess(m_pid, &exitCode);
                m_pidStatus = static_cast<int>(exitCode);
                if (m_pidStatus) reportFailure("exit status "s + std::to_string(m_pidStatus));
                CloseHandle(m_pid);
                m_pid = 0;
            } else {
                reaped = false;  // Still running, so terminate() reaps it
            }
        }
#endif
        if (reaped) {
            m_pidExited = true;
            m_pid = 0;
        }
        closeFds();
    }

    void closeFds() {
        if (m_writeFd != -1) {
            close(m_writeFd);
            m_writeFd = -1;
        }
        if (m_readFd != -1) {
            close(m_readFd);
            m_readFd = -1;
        }
    }

    // Never log, as a second process beside the logged one
    void noLog() { m_logTried = true; }
    bool open(const char* const* const cmd) {
        clear();
        setp(std::begin(m_writeBuf), std::end(m_writeBuf));
        setg(m_readBuf, m_readBuf, m_readBuf);
        if (VL_UNLIKELY(!cmd || !cmd[0])) return false;
        m_cmd = cmd;
        if (!m_logTried) {
            m_logTried = true;
            logOpen();
        }
        log("", "# Open: "s + cmd[0]);
#ifdef _VL_SOLVER_PIPE_UNIX
#if !defined(MSG_NOSIGNAL) && !defined(SO_NOSIGPIPE)
        errno = ENOTSUP;
        perror("VlRProcess::open: SIGPIPE suppression");
        return false;
#endif
        int fd_stdin[2];  // Can't use std::array
        int fd_stdout[2];  // Can't use std::array
        constexpr int P_RD = 0;
        constexpr int P_WR = 1;

        // Suppress SIGPIPE on the request endpoint without changing program signal state.
        if (VL_UNLIKELY(socketpair(AF_UNIX, SOCK_STREAM, 0, fd_stdin) != 0)) {
            perror("VlRProcess::open: socketpair");
            return false;
        }
#if !defined(MSG_NOSIGNAL) && defined(SO_NOSIGPIPE)
        const int noSigpipe = 1;
        if (VL_UNLIKELY(
                setsockopt(fd_stdin[P_WR], SOL_SOCKET, SO_NOSIGPIPE, &noSigpipe, sizeof(noSigpipe))
                != 0)) {
            perror("VlRProcess::open: SO_NOSIGPIPE");
            close(fd_stdin[P_RD]);
            close(fd_stdin[P_WR]);
            return false;
        }
#endif
        if (VL_UNLIKELY(pipe(fd_stdout) != 0)) {
            perror("VlRProcess::open: pipe");
            close(fd_stdin[P_RD]);
            close(fd_stdin[P_WR]);
            return false;
        }

        if (fd_stdin[P_RD] <= 2 || fd_stdin[P_WR] <= 2 || fd_stdout[P_RD] <= 2
            || fd_stdout[P_WR] <= 2) {
            // We'd have to rearrange all of the FD usages in this case.
            // Too unlikely; verilator isn't a daemon.
            fprintf(stderr, "stdin/stdout closed before pipe opened\n");
            close(fd_stdin[P_RD]);
            close(fd_stdin[P_WR]);
            close(fd_stdout[P_RD]);
            close(fd_stdout[P_WR]);
            return false;
        }

        const pid_t pid = fork();
        if (VL_UNLIKELY(pid < 0)) {
            perror("VlRProcess::open: fork");
            close(fd_stdin[P_RD]);
            close(fd_stdin[P_WR]);
            close(fd_stdout[P_RD]);
            close(fd_stdout[P_WR]);
            return false;
        }
        if (pid == 0) {
            // Child
            close(fd_stdin[P_WR]);
            dup2(fd_stdin[P_RD], STDIN_FILENO);
            close(fd_stdin[P_RD]);
            close(fd_stdout[P_RD]);
            dup2(fd_stdout[P_WR], STDOUT_FILENO);
            close(fd_stdout[P_WR]);
            execvp(cmd[0], const_cast<char* const*>(cmd));
            std::stringstream msg;
            msg << "VlRProcess::open: execvp(" << cmd[0] << ")";
            const std::string str = msg.str();
            perror(str.c_str());
            _exit(127);
        }
        // Parent
        m_pid = pid;
        m_pidExited = false;
        m_pidStatus = 0;
        m_readFd = fd_stdout[P_RD];
        m_writeFd = fd_stdin[P_WR];

        close(fd_stdin[P_RD]);
        close(fd_stdout[P_WR]);

        return true;
#elif defined(_VL_SOLVER_PIPE_WIN)
        SECURITY_ATTRIBUTES sa;
        sa.nLength = sizeof(SECURITY_ATTRIBUTES);
        sa.lpSecurityDescriptor = nullptr;
        sa.bInheritHandle = TRUE;  // The child must inherit the pipe ends
        HANDLE fd_stdin_rd = nullptr;  // Pipe end the child reads (we write)
        HANDLE fd_stdin_wr = nullptr;
        HANDLE fd_stdout_rd = nullptr;  // Pipe end the child writes (we read)
        HANDLE fd_stdout_wr = nullptr;
        if (VL_UNLIKELY(!CreatePipe(&fd_stdin_rd, &fd_stdin_wr, &sa, 0))) {
            fprintf(stderr, "VlRProcess::open: CreatePipe failed\n");
            return false;
        }
        if (VL_UNLIKELY(!CreatePipe(&fd_stdout_rd, &fd_stdout_wr, &sa, 0))) {
            fprintf(stderr, "VlRProcess::open: CreatePipe failed\n");
            CloseHandle(fd_stdin_rd);
            CloseHandle(fd_stdin_wr);
            return false;
        }
        // The parent's pipe ends must not be inherited, else the child holds
        // copies of them and the pipes never reach EOF after we close our side
        SetHandleInformation(fd_stdin_wr, HANDLE_FLAG_INHERIT, 0);
        SetHandleInformation(fd_stdout_rd, HANDLE_FLAG_INHERIT, 0);

        // Pass the parent's stderr through to the child, like the Unix version
        HANDLE stderrOrig = GetStdHandle(STD_ERROR_HANDLE);
        HANDLE stderrInheritable = nullptr;
        if (stderrOrig && (stderrOrig != INVALID_HANDLE_VALUE)) {
            DuplicateHandle(GetCurrentProcess(), stderrOrig, GetCurrentProcess(),
                            &stderrInheritable, 0, TRUE /* inheritable */, DUPLICATE_SAME_ACCESS);
        }

        // Build the command line string, quoting each argument
        std::string cmdline;
        for (const char* const* arg = cmd; *arg; ++arg) {
            if (arg != cmd) cmdline += ' ';
            cmdline += winQuoteArg(*arg);
        }

        STARTUPINFOA si;
        ZeroMemory(&si, sizeof(si));
        si.cb = sizeof(si);
        si.dwFlags = STARTF_USESTDHANDLES;
        si.hStdInput = fd_stdin_rd;
        si.hStdOutput = fd_stdout_wr;
        si.hStdError = stderrInheritable ? stderrInheritable : fd_stdout_wr;
        PROCESS_INFORMATION pi;
        ZeroMemory(&pi, sizeof(pi));
        const BOOL procOk
            = CreateProcessA(nullptr, &cmdline[0], nullptr, nullptr, TRUE /* inherit */,
                             CREATE_NO_WINDOW, nullptr, nullptr, &si, &pi);
        // The child's ends are consumed by the child; close our references
        CloseHandle(fd_stdin_rd);
        CloseHandle(fd_stdout_wr);
        if (stderrInheritable) CloseHandle(stderrInheritable);
        if (VL_UNLIKELY(!procOk)) {
            std::stringstream msg;
            msg << "VlRProcess::open: CreateProcess(" << cmd[0] << ") error " << GetLastError();
            const std::string str = msg.str();
            fprintf(stderr, "%s\n", str.c_str());
            CloseHandle(fd_stdin_wr);
            CloseHandle(fd_stdout_rd);
            return false;
        }
        CloseHandle(pi.hThread);  // Only the process handle is of interest
        m_pid = pi.hProcess;
        m_pidExited = false;
        m_pidStatus = 0;
        // Hand the pipe ends to the C runtime as file descriptors, so the
        // streambuf overflow/underflow read/write code is platform independent
        m_writeFd
            = _open_osfhandle(reinterpret_cast<intptr_t>(fd_stdin_wr), _O_WRONLY | _O_BINARY);
        m_readFd
            = _open_osfhandle(reinterpret_cast<intptr_t>(fd_stdout_rd), _O_RDONLY | _O_BINARY);
        if (VL_UNLIKELY(m_writeFd == -1 || m_readFd == -1)) {
            // A handle taken by _open_osfhandle is owned by its descriptor and
            // closed by closeFds; close only the one the CRT did not take
            if (m_writeFd == -1) CloseHandle(fd_stdin_wr);
            if (m_readFd == -1) CloseHandle(fd_stdout_rd);
            terminate();
            return false;
        }
        return true;
#else
        return false;
#endif
    }

private:
    void logOpen() {
        const std::string filename = Verilated::threadContextp()->solverLogFilename();
        if (filename.empty()) return;
        m_logfp = std::make_unique<std::ofstream>(filename);
        if (m_logfp.get() && m_logfp.get()->fail()) m_logfp = nullptr;
        if (!m_logfp) {
            const std::string msg = "Can't write '"s + filename + "'";
            VL_FATAL_MT("", 0, "", msg.c_str());
            return;
        }
        *m_logfp << "# Verilator solver log\n";
    }
    // Commands and replies are logged one I/O buffer at a time, and a buffer may end within
    // a line, so a logged line ends only at its own newline, or where text with a different
    // prefix follows
    void log(const std::string& prefix, const std::string& text) {
        if (VL_LIKELY(!m_logfp.get()) || text.empty()) return;
        if (m_logLineOpen && prefix != m_logLinePrefix) {
            *m_logfp << '\n';
            m_logLineOpen = false;
        }
        m_logLinePrefix = prefix;
        for (const char c : text) {
            if (!m_logLineOpen) {
                if (m_logLastTime != Verilated::threadContextp()->time()) {
                    m_logLastTime = Verilated::threadContextp()->time();
                    *m_logfp << "# [" << Verilated::threadContextp()->timeWithUnitString()
                             << "]\n";
                }
                *m_logfp << prefix;
            }
            m_logfp->put(c);
            m_logLineOpen = c != '\n';
        }
    }
};

//======================================================================
// Solver reply protocol

enum class VlSolverStatus : uint8_t { SAT, UNSAT, UNKNOWN, FAIL };

static bool isSolverError(const std::string& reply) { return reply.compare(0, 6, "(error") == 0; }

// One non-blank reply line, trimmed; false once the solver stops answering
static bool readLine(std::istream& is, std::string& liner) {
    while (std::getline(is, liner)) {
        const size_t first = liner.find_first_not_of(" \t\r");
        if (first == std::string::npos) continue;
        const size_t last = liner.find_last_not_of(" \t\r");
        liner = liner.substr(first, last - first + 1);
        return true;
    }
    return false;
}

static bool scanParenDepth(const std::string& str, int& depthr, bool& inStringr) {
    for (const char c : str) {
        if (inStringr) {
            if (c == '"') inStringr = false;
        } else if (c == '"') {
            inStringr = true;
        } else if (c == '(') {
            ++depthr;
        } else if (c == ')') {
            if (depthr == 0) return false;
            --depthr;
        }
    }
    return true;
}

// Append lines until the error s-expression started in liner is paren-balanced
static void finishErrorReply(std::istream& is, std::string& liner) {
    int depth = 0;
    bool inString = false;
    if (!scanParenDepth(liner, depth, inString)) return;
    while (depth > 0) {
        std::string chunk;
        if (!readLine(is, chunk)) return;
        liner += ' ';
        liner += chunk;
        if (!scanParenDepth(chunk, depth, inString)) return;
    }
}

void VlRandomizerState::fail_pending(const std::string& msg, const char* filename,
                                     uint32_t linenum, bool warned) {
    if (failed()) return;
    m_failPending = msg;
    m_failFilename = filename;
    m_failLinenum = linenum;
    m_failWarned = warned;
}

bool VlRandomizerState::array_size_ok(IData size, const char* name, const char* filename,
                                      uint32_t linenum) {
    // Unsigned, as a solved size of 2**31 or more is not a small negative one
    const IData maxSize = static_cast<IData>(Verilated::threadContextp()->randArrayMax());
    if (VL_LIKELY(size <= maxSize)) return true;
    // Once per randomize(), which fails at the first
    if (failed()) return false;
    const std::string msg = "randomize() returns 0: the constraints give '" + std::string{name}
                            + "' " + std::to_string(size) + " elements, over the "
                            + std::to_string(maxSize)
                            + " of +verilator+rand+array+max+<n>; constrain its size, or raise"
                              " the limit.";
    VL_WARN_MT(filename, linenum, "", msg.c_str());
    fail_pending(msg, filename, linenum, true);
    return false;
}

// Locations warned of, each once, as randomizers of every thread can warn
class VlWarnedAt final {
    VerilatedMutex m_mutex;
    std::set<std::pair<std::string, uint32_t>> m_locations VL_GUARDED_BY(m_mutex);

public:
    // Whether the location was not warned of yet, recording it
    bool add(const char* filename, uint32_t linenum) VL_MT_SAFE_EXCLUDES(m_mutex) {
        const VerilatedLockGuard lock{m_mutex};
        return m_locations.emplace(filename, linenum).second;
    }
};
static VlWarnedAt s_warnedAt;
static VlWarnedAt s_stateWarnedAt;  // Of VlRandomizerState::state_constr, as UNSATCONSTR

// Of each phased solve probed (see phasedProbeKey), whether it takes QF_BV, decided once for all
// the objects of its constraints, as randomizers of every thread can probe
class VlPhasedLogics final {
    VerilatedMutex m_mutex;
    std::unordered_map<size_t, bool> m_bvs VL_GUARDED_BY(m_mutex);

public:
    // Whether the key was probed, with its choice in bvr
    bool find(size_t key, bool& bvr) VL_MT_SAFE_EXCLUDES(m_mutex) {
        const VerilatedLockGuard lock{m_mutex};
        const auto it = m_bvs.find(key);
        if (it == m_bvs.end()) return false;
        bvr = it->second;
        return true;
    }
    void add(size_t key, bool bv) VL_MT_SAFE_EXCLUDES(m_mutex) {
        const VerilatedLockGuard lock{m_mutex};
        m_bvs.emplace(key, bv);
    }
};
static VlPhasedLogics s_phasedLogics;

void VlRandomizerState::warn_ignored(const std::string& msg, const char* filename,
                                     uint32_t linenum) {
    if (s_warnedAt.add(filename, linenum)) VL_WARN_MT(filename, linenum, "", msg.c_str());
}

void VlRandomizerState::state_constr(const std::string& what, const char* filename,
                                     uint32_t linenum, const char* why) {
    if (!Verilated::threadContextp()->warnUnsatConstr() || !s_stateWarnedAt.add(filename, linenum))
        return;
    const std::string msg = "UNSATCONSTR: randomize() reads '" + what
                            + "' through a non-rand class handle as its value before the call,"
                              " though the call randomizes its object (unsupported: "
                            + why
                            + "); read it through a rand class handle, or declare the handle"
                              " rand";
    VL_WARN_MT(filename, linenum, "", msg.c_str());
}

static void warnSolverReply(const std::string& reply) {
    static std::atomic<bool> s_warned{false};
    if (s_warned.exchange(true)) return;
    const std::string msg
        = "Solver did not answer with a status, so randomize() returns 0; warned once: " + reply;
    VL_WARN_MT(__FILE__, __LINE__, "randomize", msg.c_str());
}

// Warn of an error answering the values of soft constraints, which are then relaxed one
// chunk at a time, so that the call need not return 0
static void warnSoftValuesReply(const std::string& reply) {
    static std::atomic<bool> s_warned{false};
    if (s_warned.exchange(true)) return;
    const std::string msg = "Solver answered the values of soft constraints with an error, so "
                            "they are relaxed one chunk at a time; warned once: "
                            + reply;
    VL_WARN_MT(__FILE__, __LINE__, "randomize", msg.c_str());
}

// Whether a status is unknown with a reason, an upper-case word in parentheses
static bool isUnknownReason(const std::string& line) {
    static const std::string prefix = "unknown (";
    if (line.size() <= prefix.size() + 1 || line.compare(0, prefix.size(), prefix) != 0
        || line.back() != ')') {
        return false;
    }
    for (size_t i = prefix.size(); i + 1 < line.size(); ++i) {
        if (!std::isupper(static_cast<unsigned char>(line[i])) && line[i] != '_') return false;
    }
    return true;
}

// Read one solver status; only a print-success echo may precede it. A check under a
// resource limit may stop short, so its unknown is not warned. A reply that is not a
// status is returned in replyr, for the caller to warn of.
static VlSolverStatus readStatus(std::istream& is, bool limited, std::string& replyr) {
    std::string line;
    while (readLine(is, line)) {
        if (line == "success") continue;
        if (line == "sat") return VlSolverStatus::SAT;
        if (line == "unsat") return VlSolverStatus::UNSAT;
        // cvc5 gives its reason too: unknown (RESOURCEOUT), under a resource limit
        if (line == "unknown" || isUnknownReason(line)) {
            static std::atomic<bool> s_warnedUnknown{false};
            if (!limited && !s_warnedUnknown.exchange(true)) {
                VL_WARN_MT(__FILE__, __LINE__, "randomize",
                           "Solver returned unknown (timed out or incomplete), so randomize() "
                           "may return 0; warned once");
            }
            return VlSolverStatus::UNKNOWN;
        }
        // Consume the whole error, so the next read starts on a reply boundary
        if (isSolverError(line)) finishErrorReply(is, line);
        replyr = line;
        return VlSolverStatus::FAIL;
    }
    return VlSolverStatus::FAIL;
}

// The options of a session, sent after each (reset), as SMT-LIB 2.6 has one restore their
// defaults: models, and the unsat assumptions of checks of assumptions when asked for
static void emitSessionOptions(std::ostream& os, bool assumptions) {
    os << "(set-option :produce-models true)\n";
    if (assumptions) os << "(set-option :produce-unsat-assumptions true)\n";
}

// Read one complete paren-balanced s-expression, which may span lines
static bool readSExpr(std::istream& is, std::string& outr) {
    outr.clear();
    std::string pre;
    int depth = 0;
    bool inString = false;
    char c = 0;
    while (is.get(c)) {
        if (depth == 0) {
            if (c == '(') {
                if (!pre.empty()) break;
                outr += c;
                depth = 1;
            } else if (c == '\n') {
                if (pre == "success") pre.clear();
                if (!pre.empty()) break;
            } else if (c != ' ' && c != '\t' && c != '\r') {
                pre += c;
            }
            continue;
        }
        outr += c;
        if (inString) {
            if (c == '"') inString = false;
        } else if (c == '"') {
            inString = true;
        } else if (c == '(') {
            ++depth;
        } else if (c == ')') {
            assert(depth > 0);
            if (--depth == 0) return true;
        }
    }
    return false;
}

//======================================================================
// Solver session lifecycle

// With +verilator+rand+sampler+solver the solver's model is the random result, so
// Verilator's own sampling (UniGen2 cells and diversity pins) is skipped.
static bool solverSamples() {
    return Verilated::threadContextp()->randSampler() == VerilatedRandSampler::SAMPLER_SOLVER;
}

// Whether the solver needs (set-option :arrays-exp true) for constant arrays, as cvc5 does;
// known once it starts (see VlRandomizerState::emitSetLogic). Every randomizer in the process
// shares the one solver session, s_solverSession, which spawns its solver command once, so
// this is the same for all of them.
static std::atomic<bool> s_takesArraysExp{false};

// Owns the solver process; serializes transactions and replaces a solver that
// died or was left out of step with the reply stream
class VlSolverSession final {
    friend class VlRandomizerState;
    friend class VlSolverTxn;
    friend class VlSolverLimit;
    friend class VlSolverOptional;
    enum class State : uint8_t { UNSTARTED, LIVE, BROKEN, DISABLED };
    static constexpr int MAX_CONSEC_FAILS = 3;

    VerilatedMutex m_mutex;  // Serializes whole solver transactions
    VlRProcess m_proc VL_GUARDED_BY(m_mutex);  // Solver subprocess and its pipes
    State m_state VL_GUARDED_BY(m_mutex) = State::UNSTARTED;
    int m_consecFails VL_GUARDED_BY(m_mutex) = 0;  // Failed transactions in a row
    bool m_dirty VL_GUARDED_BY(m_mutex) = false;  // Transaction left the pipe out of step
    bool m_stale VL_GUARDED_BY(m_mutex) = false;  // Replies of later commands may be queued
    std::string m_program VL_GUARDED_BY(m_mutex);  // Storage backing m_argv
    std::vector<const char*> m_argv VL_GUARDED_BY(m_mutex);  // Solver argv
    bool m_warnedRestart VL_GUARDED_BY(m_mutex) = false;
    bool m_takesLimit VL_GUARDED_BY(m_mutex) = false;  // Takes :reproducible-resource-limit
    bool m_limited VL_GUARDED_BY(m_mutex) = false;  // Checks are under a resource limit
    uint64_t m_limitHits VL_GUARDED_BY(m_mutex) = 0;  // Checks cut short by that limit
    int m_optional VL_GUARDED_BY(m_mutex) = 0;  // VlSolverOptional scopes open
    uint64_t m_limit VL_GUARDED_BY(m_mutex) = 0;  // The resource limit, 0 for none
    // The dists and soft constraints warned of as cut short, as "file:line:column" of their
    // item (see warnSite)
    std::unordered_set<std::string> m_siteWarned VL_GUARDED_BY(m_mutex);
    // The classes warned of a solution not spread (see VlRandomizerState::classKey)
    std::unordered_set<std::string> m_spreadCutWarned VL_GUARDED_BY(m_mutex);
    // A check was cut short since the last (reset): a solver such as z3 can answer unknown to
    // later checks until a (reset), so the base is left at restart() and at the end of the
    // transaction
    bool m_cut VL_GUARDED_BY(m_mutex) = false;
    bool m_broke VL_GUARDED_BY(m_mutex) = false;  // A transaction of this call broke the solver
    bool m_holdReplies VL_GUARDED_BY(m_mutex) = false;  // Hold reply warnings (warnReply)
    // written() just after the reply of the last check of this transaction that
    // relaxSoftConstraints() found satisfied, whose model is valid while nothing else is
    // written, see modelHolds(); a transaction keeps its subprocess
    uint64_t m_satWritten VL_GUARDED_BY(m_mutex) = ~0ULL;
    std::string m_heldReply VL_GUARDED_BY(m_mutex);  // First reply warning held
    // The persistent base (+verilator+solver+persist, z3 only): the declarations and the
    // constraints of consecutive solves, kept at scope level 0 across transactions, so a solve
    // asserts only its own other constraints in a scope above them instead of after a (reset).
    // Solver answers then depend on earlier solves, so it is used only in a run with one
    // randomizing thread, and is off by default (see persistOk).
    bool m_persist VL_GUARDED_BY(m_mutex) = false;  // The base may be used in this run
    bool m_isZ3 VL_GUARDED_BY(m_mutex) = false;  // The solver names itself z3
    bool m_persistCheck VL_GUARDED_BY(m_mutex) = false;  // +verilator+solver+persist+check
    VlRProcess m_sideProc VL_GUARDED_BY(m_mutex);  // See sideSolver(), never one with the base
    bool m_sideOpen VL_GUARDED_BY(m_mutex) = false;  // m_sideProc was started
    // Of each set of dists and constraints distFixed() asked it of, in full, whether they fix them
    std::unordered_map<std::string, bool> m_distsFixed VL_GUARDED_BY(m_mutex);
    size_t m_distsFixedBytes VL_GUARDED_BY(m_mutex) = 0;  // Of those sets
    const VerilatedContext* m_persistContextp VL_GUARDED_BY(m_mutex) = nullptr;  // Its context
    std::thread::id m_persistThread VL_GUARDED_BY(m_mutex);  // The one thread randomizing
    std::string m_baseHead VL_GUARDED_BY(m_mutex);  // Logic, defines and declarations; or none
    std::vector<std::string> m_base VL_GUARDED_BY(m_mutex);  // Constraint asserts kept, in order
    std::unordered_set<std::string> m_baseSet VL_GUARDED_BY(m_mutex);  // The same, to look up
    uint64_t m_baseSolves VL_GUARDED_BY(m_mutex) = 0;  // Solves over the base since it was built
    int m_depth VL_GUARDED_BY(m_mutex) = 0;  // Scopes pushed above level 0
    // The lowest level of a scope pushed under a limit, -1 if none: z3 keeps the limit set when
    // a scope is pushed for every check in it, even once lifted, until a (pop) out of it
    int m_limitedDepth VL_GUARDED_BY(m_mutex) = -1;
    // The level a relaxation under a limit started at, whose scopes above it are popped before
    // a check without the limit (see VlRandomizerState::unlimitedSession); -1 if none
    int m_liftDepth VL_GUARDED_BY(m_mutex) = -1;
    // A reply was not the one asked for, as an error rejecting an assert, which may be one of
    // the base: the base is not kept past this transaction
    bool m_baseSuspect VL_GUARDED_BY(m_mutex) = false;

public:
    std::iostream& os() VL_REQUIRES(m_mutex) { return m_proc; }
    // The pipe may hold bytes of an abandoned reply, so replace the solver
    void abandon() VL_REQUIRES(m_mutex) { m_dirty = true; }
    // A reply failed, was abandoned or never came, in this transaction
    bool failed() const VL_REQUIRES(m_mutex) { return m_stale || m_dirty || m_proc.fail(); }
    // Start a randomize() call
    void beginCall() VL_REQUIRES(m_mutex) { m_broke = false; }
    // Whether a transaction of this call broke the solver
    bool broke() const VL_REQUIRES(m_mutex) { return m_broke; }
    // End a randomize() call. One returning 1 has its solution, so is not a failed one even if
    // the solver broke after finding it; one returning 0 because the solver broke says so.
    void endCall(bool result) VL_REQUIRES(m_mutex) {
        if (result) {
            m_consecFails = 0;
        } else if (m_broke && !m_warnedRestart) {
            m_warnedRestart = true;
            VL_WARN_MT(__FILE__, __LINE__, "randomize",
                       "Solver died or replied unreadably, so this randomize() returned 0; "
                       "restarting it, warned once");
        }
    }
    // Warn of a reply that is not the one asked for. While a solution is spread the warning
    // is held, for nextRandomize() to give if the call returns 0: a call that keeps its
    // solution returns 1, and warns that the spreading failed instead.
    void warnReply(const std::string& reply) VL_REQUIRES(m_mutex) {
        m_baseSuspect = true;
        if (!m_holdReplies) {
            warnSolverReply(reply);
        } else if (m_heldReply.empty()) {
            m_heldReply = reply;
        }
    }
    void holdReplies(bool hold) VL_REQUIRES(m_mutex) { m_holdReplies = hold; }
    // Mark the reply just read of a check as satisfied; it was read right after the check
    void markSatisfied() VL_REQUIRES(m_mutex) { m_satWritten = m_proc.written(); }
    // Whether nothing was written since the check markSatisfied() marked, so its model stands
    bool modelHolds() const VL_REQUIRES(m_mutex) { return m_satWritten == m_proc.written(); }
    // A scope, counted so the base is found again at level 0
    void push() VL_REQUIRES(m_mutex) {
        m_proc << "(push 1)\n";
        ++m_depth;
        if (m_limited && m_limitedDepth < 0) m_limitedDepth = m_depth;
    }
    void pop() VL_REQUIRES(m_mutex) { popTo(m_depth - 1); }
    // Pop the scopes above level depth
    void popTo(int depth) VL_REQUIRES(m_mutex) {
        if (m_depth > depth) m_proc << "(pop " << (m_depth - depth) << ")\n";
        m_depth = std::min(m_depth, depth);
        if (m_depth < m_limitedDepth) m_limitedDepth = -1;
        if (m_depth <= m_liftDepth) m_liftDepth = -1;
    }
    int depth() const VL_REQUIRES(m_mutex) { return m_depth; }
    // The lowest level of a scope pushed under a limit, -1 if none
    int limitedDepth() const VL_REQUIRES(m_mutex) { return m_limitedDepth; }
    // Pop the scopes above depth before a later check without the limit
    void deferLift(int depth) VL_REQUIRES(m_mutex) { m_liftDepth = depth; }
    int liftDepth() const VL_REQUIRES(m_mutex) { return m_liftDepth; }
    // A (reset) within a solve, which keeps the base: back to level 0 then. After a check cut
    // short, the base is left too, as the solver may answer unknown to later checks over it
    void restart() VL_REQUIRES(m_mutex) {
        if (m_baseHead.empty() || m_cut) {
            reset();
        } else {
            popToBase();
        }
    }
    // A (reset), leaving any base
    void reset() VL_REQUIRES(m_mutex) {
        m_proc << "(reset)\n";
        dropBase();
        m_cut = false;
        m_limitedDepth = -1;
        m_liftDepth = -1;
    }
    // A second solver, started at its first use, not logged: its checks leave the session's own
    // solver, and so the values it gives, as they were. nullptr if it cannot be used.
    std::iostream* sideSolver() VL_REQUIRES(m_mutex) {
        if (!m_sideOpen) {
            m_sideOpen = true;
            m_sideProc.noLog();
            // cppcheck-suppress knownConditionTrueFalse  // open() fails at runtime
            if (!m_sideProc.open(m_argv.data())) m_sideProc.setstate(std::ios::failbit);
        }
        return m_sideProc.fail() ? nullptr : &m_sideProc;
    }
    // The status of a check by the side solver, not warned of if unknown, as the call can do
    // without it. A reply that is not one may leave others queued, so it is asked no more.
    VlSolverStatus sideStatus() VL_REQUIRES(m_mutex) {
        std::string reply;
        const VlSolverStatus status = ::readStatus(m_sideProc, true, reply);
        if (status == VlSolverStatus::FAIL) m_sideProc.setstate(std::ios::failbit);
        return status;
    }
    // Leave the base, for a solve that builds all it asserts itself, as after a (reset)
    void leaveBase() VL_REQUIRES(m_mutex) {
        // Also after a check cut short, as the solver may answer unknown to later checks
        if (m_baseHead.empty()) return;
        reset();
    }
    // Whether a solve may be made over the base: in a run that persists, from its one thread.
    // Another thread randomizing too breaks what the user asserted with the option; from then
    // on, every solve is made afresh.
    bool persistOk() VL_REQUIRES(m_mutex) {
        if (!m_persist) return false;
        if (std::this_thread::get_id() == m_persistThread
            && Verilated::threadContextp() == m_persistContextp) {
            return true;
        }
        m_persist = false;
        leaveBase();
        VL_WARN_MT("", 0, "randomize",
                   "+verilator+solver+persist was given, but randomize() was called from more "
                   "than one thread or context, so this run's random results are not "
                   "reproducible; solving each call afresh from now on.");
        return false;
    }
    // The reply warning held, which is then cleared
    std::string takeHeldReply() VL_REQUIRES(m_mutex) {
        std::string reply;
        reply.swap(m_heldReply);
        return reply;
    }

    // Read a check-sat status; once one fails, so does every later read until resync().
    // afterCut allows the check after one cut short in this session, whose answer is taken only
    // if not unknown (a satisfied one is a model): z3 answers unknown after a check cut short to
    // the checks of a scope pushed under the limit, until a (pop) out of it. The session stays
    // cut short, so no other check follows it
    VlSolverStatus readStatus(bool afterCut = false) VL_REQUIRES(m_mutex) {
        // The failed read may have taken an error answering an earlier command of the batch
        // (SMT-LIB 2.6 section 4.1.2), so later replies cannot be matched to their commands
        if (m_stale) return VlSolverStatus::FAIL;
#ifdef VL_DEBUG
        if (VL_UNLIKELY(m_optional && m_takesLimit && !m_limited)) {
            VL_FATAL_MT(__FILE__, __LINE__, "randomize",
                        "Internal: a check after the call's solution is not limited");
        }
        // z3 can answer unknown to every check after one cut short, until a (reset)
        if (VL_UNLIKELY(m_cut && !afterCut)) {
            VL_FATAL_MT(__FILE__, __LINE__, "randomize",
                        "Internal: a check in a session with a check cut short");
        }
        // Nor is a check without a limit made in a scope pushed under one
        if (VL_UNLIKELY(!m_limited && m_limitedDepth >= 0 && m_depth >= m_limitedDepth)) {
            VL_FATAL_MT(__FILE__, __LINE__, "randomize",
                        "Internal: a check without a limit in a scope with one under a limit");
        }
#endif
        std::string reply;  // A reply that is not a status
        const VlSolverStatus status = ::readStatus(m_proc, m_limited, reply);
        if (status == VlSolverStatus::UNKNOWN && m_limited) ++m_limitHits;
        if (!reply.empty()) warnReply(reply);
        m_stale = status == VlSolverStatus::FAIL;
        m_cut |= status == VlSolverStatus::UNKNOWN && m_limited;
        return status;
    }
    // An unreadable reply means text of it may still be queued, so it is not
    // safe to read anything more from this solver
    bool readSExpr(std::string& outr) VL_REQUIRES(m_mutex) {
        if (::readSExpr(m_proc, outr)) return true;
        abandon();
        return false;
    }
    // Checks cut short by their resource limit so far
    uint64_t limitHits() const VL_REQUIRES(m_mutex) { return m_limitHits; }
    // Limit the effort of each later check, or lift the limit with 0; a solver that does
    // not take the option checks without one
    void limitChecks(uint64_t limit) VL_REQUIRES(m_mutex) {
        m_limit = limit;
        if (!m_takesLimit || (!limit && !m_limited)) return;
        emitLimit(m_proc, limit);
        m_limited = limit != 0;
    }
    uint64_t limit() const VL_REQUIRES(m_mutex) { return m_limit; }
    // Whether checks are under a resource limit
    bool limited() const VL_REQUIRES(m_mutex) { return m_limited; }
    // Whether checks can be limited
    bool takesLimit() const VL_REQUIRES(m_mutex) { return m_takesLimit; }
    // Whether a check was cut short since the last (reset)
    bool cut() const VL_REQUIRES(m_mutex) { return m_cut; }
    bool isZ3() const VL_REQUIRES(m_mutex) { return m_isZ3; }  // Whether the solver is z3
    static void emitLimit(std::ostream& os, uint64_t limit) {
        os << "(set-option :reproducible-resource-limit " << limit << ")\n";
    }

    // Start a transaction, spawning or respawning the solver as needed
    bool begin() VL_REQUIRES(m_mutex) {
        m_dirty = false;
        if (m_state == State::BROKEN && m_consecFails >= MAX_CONSEC_FAILS) {
            m_state = State::DISABLED;
            VL_WARN_MT(__FILE__, __LINE__, "randomize",
                       "Solver failed repeatedly, so randomize() returns 0 from now on");
        }
        if (m_state == State::UNSTARTED || m_state == State::BROKEN) {
            dropBase();
            spawn();
        }
        return m_state == State::LIVE;
    }

    // End a transaction; a solver left out of step or dead is replaced next time
    void end() VL_REQUIRES(m_mutex) {
        if (m_stale && !m_dirty) resync();
        bool healthy = !m_dirty && !m_proc.fail() && !m_stale;
        const bool cutShort = std::exchange(m_cut, false);
        if (healthy && !m_baseHead.empty() && !std::exchange(m_baseSuspect, false) && !cutShort
            && depthChecked()) {
            popToBase();
        } else {
            dropBase();
            healthy = !m_dirty && !m_proc.fail();
            if (healthy) m_proc << "(reset)\n";
            m_limitedDepth = -1;
            m_liftDepth = -1;
        }
        if (healthy) {
            m_proc.flush();
            healthy = !m_proc.fail();
        }
        if (healthy) {
            m_consecFails = 0;
        } else {
            m_proc.terminate();
            m_state = State::BROKEN;
            m_broke = true;
            ++m_consecFails;
        }
        m_dirty = false;
        m_stale = false;
    }

private:
    void dropBase() VL_REQUIRES(m_mutex) {
        m_baseSuspect = false;
        m_baseHead.clear();
        m_base.clear();
        m_baseSet.clear();
        m_baseSolves = 0;
        m_depth = 0;
    }
    // Whether the scopes counted are the solver's, as +verilator+solver+persist+check asks
    bool depthChecked() VL_REQUIRES(m_mutex) {
        if (!m_persistCheck) return true;
        m_proc << "(get-info :assertion-stack-levels)\n";
        std::string reply;
        if (readSExpr(reply)
            && reply.find(":assertion-stack-levels " + std::to_string(m_depth) + ')')
                   != std::string::npos) {
            return true;
        }
        VL_WARN_MT(__FILE__, __LINE__, "randomize",
                   "Internal: +verilator+solver+persist+check: the solver's scopes are not those "
                   "counted");
        return false;
    }
    void popToBase() VL_REQUIRES(m_mutex) {
        if (m_depth) m_proc << "(pop " << m_depth << ")\n";
        m_depth = 0;
        if (m_limitedDepth > 0) m_limitedDepth = -1;
        m_liftDepth = -1;
    }
    // Skip queued replies up to an echoed marker, as resync(), and tell whether one was the
    // reply to (get-info :name) of the solver 'namep'
    bool repliesName(const char* namep, std::string* namerp) VL_REQUIRES(m_mutex) {
        m_proc << "(echo \"vl_resync\")\n";
        const std::string quoted = std::string{"\""} + namep + "\"";
        std::string line;
        bool named = false;
        while (readLine(m_proc, line) && line != "vl_resync" && line != "\"vl_resync\"") {
            const size_t first = line.find(":name \"");
            if (first != std::string::npos) {
                const size_t start = first + std::strlen(":name \"");
                const size_t closeq = line.find('"', start);
                if (closeq != std::string::npos) *namerp = line.substr(start, closeq - start);
            }
            named |= line.find(":name") != std::string::npos
                     && line.find(quoted) != std::string::npos;
            if (isSolverError(line)) finishErrorReply(m_proc, line);
        }
        return named && !m_proc.fail();
    }
    // Skip queued replies up to an echoed marker, and tell whether all were print-success
    // echoes; a solver that went away stays out of step
    bool resync() VL_REQUIRES(m_mutex) {
        m_proc << "(echo \"vl_resync\")\n";
        std::string line;
        bool quiet = true;
        // SMT-LIB 2.6 section 4.2.9 echoes the string with its quotes, z3 without them
        while (readLine(m_proc, line) && line != "vl_resync" && line != "\"vl_resync\"") {
            quiet &= line == "success";
            // A queued error is read whole, as its text may hold a line like the marker
            if (isSolverError(line)) finishErrorReply(m_proc, line);
        }
        if (!m_proc.fail()) m_stale = false;
        return quiet && !m_proc.fail();
    }

    // A solver that will not start is not started again
    void spawn() VL_REQUIRES(m_mutex) {
        if (m_argv.empty()) {
            m_program = Verilated::threadContextp()->solverProgram();
            m_argv.emplace_back(&m_program[0]);
            for (char* argp = &m_program[0]; *argp; ++argp) {
                if (*argp == ' ') {
                    *argp = '\0';
                    m_argv.emplace_back(argp + 1);
                }
            }
            m_argv.emplace_back(nullptr);
        }
        m_proc.open(m_argv.data());
        m_limitedDepth = -1;
        // Names the sampler in the +verilator+solver+file log
        m_proc << "; sampler: " << (solverSamples() ? "solver" : "default") << "\n";
        m_proc << "(set-logic QF_ABV)\n";
        m_proc << "(check-sat)\n";
        // A solver without the option answers it with 'unsupported' or an error
        emitLimit(m_proc, 0);
        m_proc << "(reset)\n";
        if (readStatus() == VlSolverStatus::SAT) {
            m_takesLimit = resync();
            // cvc5 has constant arrays only in its experimental arrays solver (see
            // takesArraysExp). Asked by name, as z3 also writes to its standard error, which is
            // the simulation's, when asked for an option it lacks.
            m_proc << "(get-info :name)\n";
            std::string name;
            s_takesArraysExp = repliesName("cvc5", &name);
            // cppcheck-suppress knownConditionTrueFalse  // repliesName() sets name
            m_isZ3 = name == "Z3" || name == "z3";
            if (m_state == State::UNSTARTED) {
                // Decided once per run, from the thread making the first solve
                m_persist = m_isZ3 && Verilated::threadContextp()->solverPersist()
                            && Verilated::threadContextp()->threads() <= 1;
                m_persistCheck = m_persist && Verilated::threadContextp()->solverPersistCheck();
                m_persistThread = std::this_thread::get_id();
                m_persistContextp = Verilated::threadContextp();
            }
            m_state = State::LIVE;
            m_dirty = false;
            return;
        }
        m_proc.terminate();
        m_state = State::DISABLED;
        std::stringstream msg;
        msg << "Unable to communicate with SAT solver, please check its installation or specify a "
               "different one in VERILATOR_SOLVER environment variable.\n";
        msg << " ... Tried: $";
        for (const char* const* argp = m_argv.data(); *argp; ++argp) msg << ' ' << *argp;
        msg << '\n';
        const std::string str = msg.str();
        VL_WARN_MT("", 0, "randomize", str.c_str());
    }
};

// Most calls a break of the solver while spreading pauses an object's spreading for; each
// further break doubles the pause, up to this
static constexpr uint32_t spreadPauseMax = 1024;

// Constructed before main(), so nothing here may touch the thread context
static VlSolverSession s_solverSession;
thread_local std::vector<VlRandomizerState::InlineCall> VlRandomizerState::s_inlineCalls;

std::atomic<uint64_t> VlRandomizeCall::s_calls{0};
thread_local VlRandomizeCall::State VlRandomizeCall::s_st;
thread_local std::vector<uint64_t> VlRandomizeCall::s_stamps;
thread_local std::vector<VlRandomizeCall::Kept> VlRandomizeCall::s_kept;
void VlRandomizeCall::restoreKept() VL_MT_SAFE {
    // Those set by the call by user code returning: stamps increase, so those of calls by user
    // code later than the call returned to, which a call by an object holding the object keeps
    State& st = s_st;
    while (!s_kept.empty() && s_kept.back().m_by > st.m_stamp) {
        *s_kept.back().m_stampp = s_kept.back().m_stamp;
        s_kept.pop_back();
        --st.m_keptCount;
    }
}

thread_local std::unordered_set<const void*>* VlRandomizeCall::s_reachedp = nullptr;
thread_local bool VlRandomizeCall::s_reachedTwice = false;
void VlRandomizeCall::reachBegin() VL_MT_SAFE {
    // Not nested: the walk only reaches objects, randomizing none
    static thread_local std::unordered_set<const void*> t_reached;
    t_reached.clear();
    s_reachedp = &t_reached;
    s_reachedTwice = false;
}

bool VlRandomizeCall::reachEnd() VL_MT_SAFE {
    s_reachedp = nullptr;
    return s_reachedTwice;
}

std::vector<VlRandomizeCall::JointFrame>& VlRandomizeCall::jointFrames() VL_MT_SAFE {
    static thread_local std::vector<JointFrame> t_frames;
    return t_frames;
}

void VlRandomizeCall::jointEnd(bool ok) VL_MT_SAFE {
    std::vector<JointFrame>& frames = jointFrames();
    if (!ok) {
        // A failed randomize() leaves the objects to be randomized again (18.6.3)
        std::vector<std::pair<uint64_t*, uint64_t>>& stamps = frames.back().stamps;
        for (auto it = stamps.rbegin(); it != stamps.rend(); ++it) *it->first = it->second;
    }
    frames.pop_back();
}
void VlRandomizeCall::badMemberCall() VL_MT_SAFE {
    VL_FATAL_MT(__FILE__, __LINE__, "",
                "Internal Error: randomize() entered with a call origin left set");
    VL_UNREACHABLE;
}
void VlRandomizeCall::badExit() VL_MT_SAFE {
    VL_FATAL_MT(__FILE__, __LINE__, "", "Internal Error: randomize() exit without enter");
    VL_UNREACHABLE;
}

// One solver transaction; the caller holds the session mutex
class VlSolverTxn final {
    VlSolverSession& m_sess;
    const bool m_ok;  // Session transaction began successfully

public:
    explicit VlSolverTxn(VlSolverSession& sess) VL_REQUIRES(sess.m_mutex)
        : m_sess{sess}
        , m_ok{sess.begin()} {}
    // Analysis cannot see through the reference member back to the caller's lock
    ~VlSolverTxn() VL_NO_THREAD_SAFETY_ANALYSIS {
        if (m_ok) m_sess.end();
    }
    bool ok() const { return m_ok; }
};

// Marks the checks within its scope as ones the call can do without, once it has a solution,
// which a solver that takes a resource limit must make under one (checked with VL_DEBUG, see
// readStatus)
class VlSolverOptional final {
    VlSolverSession& m_sess;  // The session whose checks it marks

public:
    explicit VlSolverOptional(VlSolverSession& sess) VL_REQUIRES(sess.m_mutex)
        : m_sess{sess} {
        ++sess.m_optional;
    }
    // Analysis cannot see through the reference member back to the caller's lock
    ~VlSolverOptional() VL_NO_THREAD_SAFETY_ANALYSIS { --m_sess.m_optional; }
};

// Limits each solver check while it lives: a check cut short keeps the solution found, but a
// main check must never be, so the limit is lifted on every exit. One within another limits
// checks by its own limit; no check follows it within the outer one.
class VlSolverLimit final {
    VlSolverSession& m_sess;  // The session whose checks it limits

public:
    VlSolverLimit(VlSolverSession& sess, uint64_t limit) VL_REQUIRES(sess.m_mutex)
        : m_sess{sess} {
        sess.limitChecks(limit);
    }
    // Analysis cannot see through the reference member back to the caller's lock
    ~VlSolverLimit() VL_NO_THREAD_SAFETY_ANALYSIS { m_sess.limitChecks(0); }
};

// One SMT-LIB term from a solver reply: a symbol or literal, or a parenthesized term
// through its balancing ')'. Stops before a ')' that closes an enclosing term.
static std::string readSMTTerm(std::istream& is) {
    std::string term;
    int depth = 0;
    char c = 0;
    is >> std::ws;
    while (is.get(c)) {
        if (depth == 0 && (c == ')' || std::isspace(static_cast<unsigned char>(c)))) {
            is.unget();
            break;
        }
        term += c;
        if (c == '(') {
            ++depth;
        } else if (c == ')' && --depth == 0) {
            break;
        }
    }
    return term;
}

// The last term of an S-expression, consuming its closing ')'. Anything else before the ')'
// is kept in the result, so that it is no longer a valid term.
static std::string readSMTLastTerm(std::istream& is) {
    const std::string term = readSMTTerm(is);
    std::string rest;
    std::getline(is >> std::ws, rest, ')');
    return rest.empty() ? term : term + ' ' + rest;
}

// Array name of a (possibly nested) (select <array> <index>) term, appending its
// index terms in declaration order, the leftmost first; any other term is returned as is.
static std::string parseSelect(const std::string& term, std::vector<std::string>& indices) {
    std::istringstream is{term};
    std::string op;
    is >> op;
    if (op != "(select") return term;
    const std::string name = parseSelect(readSMTTerm(is), indices);
    indices.push_back(readSMTLastTerm(is));
    return name;
}

//======================================================================
// VlRandomizerState:: Methods

void VlRandomVar::emitGetValue(std::ostream& s) const { s << ' ' << m_name; }
void VlRandomVar::emitExtract(std::ostream& s, int i) const {
    s << " ((_ extract " << i << ' ' << i << ") " << m_name << ')';
}
void VlRandomVar::emitType(std::ostream& s) const { s << "(_ BitVec " << width() << ')'; }
// A scalar var IS its only element, so "element j" is just the whole var.
void VlRandomVar::emitElement(std::ostream& s, int /*j*/) const { s << ' ' << m_name; }
// Of drawUnique, its only caller, which draws just the elements of arrays, each with a domain
// registered of a foreach (V3SolverSmt newUniqueDomainp)
// LCOV_EXCL_START
const std::string& VlRandomVar::elementTerm(int /*j*/) const {
    VL_FATAL_MT(__FILE__, __LINE__, "randomize",
                "Internal: Element term of a variable not an array");
    return m_name;
}
// LCOV_EXCL_STOP
// Serialize the current runtime value as an SMT-LIB binary literal. Used by
// randomize(null) to pin a var via `(assert (= var #b...))`. Binary (#b)
// rather than hex (#x) sidesteps SMT-LIB's hex-width-multiple-of-4 rule.
void VlRandomVar::emitConcreteValue(std::ostream& s, int j) const {
    const int w = width();
    const void* const dp = datap(j);
    s << "#b";
    for (int i = w - 1; i >= 0; --i) {
        int bit = 0;
        if (w <= VL_BYTESIZE) {
            bit = (*static_cast<const CData*>(dp) >> i) & 1;
        } else if (w <= VL_SHORTSIZE) {
            bit = (*static_cast<const SData*>(dp) >> i) & 1;
        } else if (w <= VL_IDATASIZE) {
            bit = (*static_cast<const IData*>(dp) >> i) & 1;
        } else if (w <= VL_QUADSIZE) {
            bit = (*static_cast<const QData*>(dp) >> i) & 1;
        } else {
            const WDataInP wp = WDataInP::external(static_cast<const EData*>(dp));
            bit = (wp[VL_BITWORD_E(i)] >> VL_BITBIT_E(i)) & 1;
        }
        s << (bit ? '1' : '0');
    }
}
int VlRandomVar::totalWidth() const { return m_width; }
// Rewrite an indexed bit-vector literal (_ bvX n), of the expected 'width', as the binary
// literal #b of the same value, so a reply may use either SMT-LIB 2.6 notation. Anything
// else, including an indexed literal of another width, is left for validSMTNum to reject.
static void smtIndexedToBinary(std::string& valr, int width) {
    if (valr.compare(0, 1, "(") != 0) return;
    // The term's tokens, single-spaced, so any whitespace between them is accepted
    std::istringstream is{valr.substr(1, valr.size() - 2)};
    std::string literal = "(";
    for (std::string token; is >> token;) literal += token + ' ';
    literal.back() = ')';
    if (literal.compare(0, 5, "(_ bv") != 0) return;
    const std::string numeral = literal.substr(5, literal.find(' ', 5) - 5);
    // A value below 2^width has at most width digits; size() - 1 also rejects no digits
    if (numeral.find_first_not_of("0123456789") != std::string::npos
        || numeral.size() - 1 >= static_cast<size_t>(width)
        || literal.compare(5 + numeral.size(), std::string::npos,
                           " " + std::to_string(width) + ")")
               != 0) {
        return;
    }
    // Decimal to binary a word at a time; SMT-LIB makes X >= 2^n an error
    std::vector<EData> words((static_cast<size_t>(width) + VL_EDATASIZE - 1) / VL_EDATASIZE, 0);
    bool overflow = false;
    for (const char digit : numeral) {
        QData carry = digit - '0';
        for (EData& word : words) {
            carry += static_cast<QData>(word) * 10;
            word = static_cast<EData>(carry);
            carry >>= VL_EDATASIZE;
        }
        overflow |= carry != 0;
    }
    overflow |= (words.back() & ~VL_MASK_E(width)) != 0;
    if (overflow) return;
    // In binary, as bsat() sends the value back to the solver, and #x spells only widths that
    // are a multiple of 4
    valr = "#b";
    for (int i = width - 1; i >= 0; --i) {
        valr += ((words[VL_BITWORD_E(i)] >> VL_BITBIT_E(i)) & 1) ? '1' : '0';
    }
}

// True if val is "#b/#o/#x/#h" followed by digits legal for that base
static bool validSMTNum(const std::string& val) {
    if (val.size() < 2 || val[0] != '#') return false;
    size_t i = 1;
    int base;
    switch (val[i++]) {
    case 'b': base = 2; break;
    case 'o': base = 8; break;
    case 'h':  // FALLTHRU
    case 'x': base = 16; break;
    default: return false;
    }
    const size_t end = val.find_last_not_of(" \t\r");
    if (end < i) return false;
    for (; i <= end; ++i) {
        const char c = val[i];
        int digit;
        if (c >= '0' && c <= '9') {
            digit = c - '0';
        } else if (c >= 'a' && c <= 'f') {
            digit = c - 'a' + 10;
        } else if (c >= 'A' && c <= 'F') {
            digit = c - 'A' + 10;
        } else {
            return false;
        }
        if (digit >= base) return false;
    }
    return true;
}

// Width in bits of val, which must have passed validSMTNum
static size_t smtNumWidth(const std::string& val) {
    const size_t digits = val.size() - 2;
    switch (val[1]) {
    case 'b': return digits;
    case 'o': return 3 * digits;
    default: return 4 * digits;
    }
}

// True if val, which must have passed validSMTNum, is a value for a variable of width bits.
// A #b or #x literal has a bit-vector sort, which must be the variable's; the octal and #h
// forms are not SMT-LIB literals and keep being read by value only.
static bool smtValueOfWidth(const std::string& val, int width) {
    return (val[1] != 'b' && val[1] != 'x') || smtNumWidth(val) == static_cast<size_t>(width);
}

// True if val is an SMT-LIB literal of width bits, after rewriting an indexed literal as binary:
// a value sent back to the solver must be one
static bool smtLiteralOfWidth(std::string& valr, size_t width) {
    smtIndexedToBinary(valr, static_cast<int>(width));
    return validSMTNum(valr) && (valr[1] == 'b' || valr[1] == 'x') && smtNumWidth(valr) == width;
}

// The tokens of an SMT-LIB term: each parenthesis, and each symbol or literal between them
static std::vector<std::string> smtTokens(const std::string& term) {
    std::vector<std::string> tokens;
    for (size_t i = 0; i < term.size();) {
        const char c = term[i];
        size_t end = i + 1;
        if (std::isspace(static_cast<unsigned char>(c))) {
            ++i;
            continue;
        } else if (c != '(' && c != ')') {
            end = term.find_first_of("() \t\r\n", i);
            if (end == std::string::npos) end = term.size();
        }
        tokens.emplace_back(term, i, end - i);
        i = end;
    }
    return tokens;
}

static const std::string& smtToken(const std::vector<std::string>& tokens, size_t i) {
    static const std::string s_end;
    return i < tokens.size() ? tokens[i] : s_end;
}

// Reads at tokens[i] a literal of width bits, plain or indexed (_ bvX n), into *literalp if
// given, as binary or hexadecimal
static bool smtReadLiteral(const std::vector<std::string>& tokens, size_t& i, size_t width,
                           std::string* literalp = nullptr) {
    std::string literal = smtToken(tokens, i++);
    if (literal == "(") {
        // (_ bvX n), whose spelling smtLiteralOfWidth checks
        if (smtToken(tokens, i + 3) != ")") return false;
        literal += smtToken(tokens, i) + ' ' + smtToken(tokens, i + 1) + ' '
                   + smtToken(tokens, i + 2) + ')';
        i += 4;
    }
    const bool ok = smtLiteralOfWidth(literal, width);
    if (literalp) *literalp = literal;
    return ok;
}

// For each token, one past the term that starts there, found for all at once
static std::vector<size_t> smtTermEnds(const std::vector<std::string>& tokens) {
    std::vector<size_t> ends(tokens.size(), tokens.size());  // An unclosed '(' runs to the end
    std::vector<size_t> opens;
    for (size_t i = 0; i < tokens.size(); ++i) {
        if (tokens[i] == "(") {
            opens.push_back(i);
            continue;
        }
        ends[i] = i + 1;
        if (tokens[i] == ")" && !opens.empty()) {
            ends[opens.back()] = i + 1;
            opens.pop_back();
        }
    }
    return ends;
}

// True if name is an SMT-LIB simple symbol other than a reserved word
static bool smtSimpleSymbol(const std::string& name) {
    // The reserved words, then the command names, which SMT-LIB 2.6 also reserves
    static const std::unordered_set<std::string> s_reserved{"!",
                                                            "_",
                                                            "as",
                                                            "BINARY",
                                                            "DECIMAL",
                                                            "exists",
                                                            "forall",
                                                            "HEXADECIMAL",
                                                            "let",
                                                            "match",
                                                            "NUMERAL",
                                                            "par",
                                                            "STRING",
                                                            "assert",
                                                            "check-sat",
                                                            "check-sat-assuming",
                                                            "declare-const",
                                                            "declare-datatype",
                                                            "declare-datatypes",
                                                            "declare-fun",
                                                            "declare-sort",
                                                            "define-fun",
                                                            "define-fun-rec",
                                                            "define-funs-rec",
                                                            "define-sort",
                                                            "echo",
                                                            "exit",
                                                            "get-assertions",
                                                            "get-assignment",
                                                            "get-info",
                                                            "get-model",
                                                            "get-option",
                                                            "get-proof",
                                                            "get-unsat-assumptions",
                                                            "get-unsat-core",
                                                            "get-value",
                                                            "pop",
                                                            "push",
                                                            "reset",
                                                            "reset-assertions",
                                                            "set-info",
                                                            "set-logic",
                                                            "set-option"};
    if (std::isdigit(static_cast<unsigned char>(name[0])) || s_reserved.count(name)) return false;
    for (const char c : name) {
        if (!std::isalnum(static_cast<unsigned char>(c))
            && (c == '\0' || !std::strchr("~!@$%^&*_-+=<>.?/", c))) {
            return false;
        }
    }
    return true;
}

// Reads values of a sort written as emitType() writes one, (_ BitVec <width>) or (Array
// (_ BitVec <index>) <element sort>), as solvers write them in a model: literals, constant arrays
// with stores into them, and lets naming any of these. A sort is named by the position in the
// sort's tokens where it opens.
class VlSMTValueReader final {
    // Bounds the stack a malformed reply can use; solvers nest lets in a let's term, which is
    // read without recursion, so only a dimension or a let in a bound term adds a level
    static constexpr int MAX_DEPTH = 100;
    const std::vector<std::string>& m_tokens;  // The reply's tokens
    const std::vector<std::string>& m_sort;  // The array sort's tokens, as emitType() writes it
    // Bound terms by where they start, which names the scope they are read in
    std::map<std::pair<size_t, size_t>, bool> m_validAt;  // (Term, sort) -> whether a value of it
    // Name -> terms it binds, innermost last
    std::unordered_map<std::string, std::vector<size_t>> m_names;
    // Token -> one past the term starting there, so skipping a term costs nothing
    const std::vector<size_t> m_ends;
    const std::vector<size_t> m_sortEnds;  // The same for the sort's tokens

    const std::string& tok(size_t i) const { return smtToken(m_tokens, i); }
    size_t termEnd(size_t i) const { return i < m_ends.size() ? m_ends[i] : i; }
    // Whether a let names a variable this, so it no longer names a function
    bool bound(const std::string& name) const {
        const auto it = m_names.find(name);
        return it != m_names.end() && !it->second.empty();
    }
    bool isArray(size_t s) const { return smtToken(m_sort, s + 1) == "Array"; }
    // An array sort's (Array <index sort> <element sort>): its index sort, (_ BitVec <width>)
    static size_t indexSort(size_t s) { return s + 2; }
    size_t elementSort(size_t s) const { return m_sortEnds[indexSort(s)]; }

    // Reads at m_tokens[i] lets and the term they scope, a value of the sort at s. Solvers nest
    // one let per shared term, so nested lets are read without recursion, and each bound term
    // is checked once against every sort where it is bound, the names it uses being checked
    // already, so a chain of names costs no stack either. A term starting at a given token is
    // always read in the same scope, so a check is kept for every read of that let.
    bool readLets(size_t& i, size_t s, int depth) {
        std::vector<std::map<std::string, size_t>> lets;  // Each let's names -> bound terms
        bool ok = true;
        while (ok && tok(i) == "(" && tok(i + 1) == "let") {
            i += 2;
            ok = tok(i++) == "(" && tok(i) == "(";  // At least one binding
            lets.emplace_back();
            while (ok && tok(i) == "(") {
                const std::string& name = tok(++i);
                const size_t begin = i + 1;
                bool valid = false;  // Of some sort, used or not, as it goes back to the solver
                for (size_t t = 0; t < m_sort.size(); ++t) {
                    if (m_sort[t] != "(") continue;
                    auto it = m_validAt.find({begin, t});
                    if (it == m_validAt.end()) {
                        size_t j = begin;
                        const bool validAt = read(j, t, depth + 1);
                        it = m_validAt.emplace(std::make_pair(begin, t), validAt).first;
                    }
                    valid = valid || it->second;
                }
                i = termEnd(begin);
                ok = valid && smtSimpleSymbol(name) && lets.back().emplace(name, begin).second
                     && tok(i++) == ")";
            }
            ok = ok && tok(i++) == ")";
            // Bound only now, for the term: let binds in parallel
            for (const auto& binding : lets.back())
                m_names[binding.first].push_back(binding.second);
        }
        ok = ok && read(i, s, depth + 1);
        for (const auto& let : lets) {
            ok = ok && tok(i++) == ")";
            for (const auto& binding : let) m_names[binding.first].pop_back();
        }
        return ok;
    }

public:
    VlSMTValueReader(const std::vector<std::string>& tokens, const std::vector<std::string>& sort)
        : m_tokens{tokens}
        , m_sort{sort}
        , m_ends{smtTermEnds(tokens)}
        , m_sortEnds{smtTermEnds(sort)} {}

    // Reads at m_tokens[i] a value of the sort at s
    bool read(size_t& i, size_t s, int depth) {
        if (depth > MAX_DEPTH) return false;
        if (tok(i) != "(") {
            const auto it = m_names.find(tok(i));
            if (it != m_names.end() && !it->second.empty()) {
                ++i;
                const auto valid = m_validAt.find({it->second.back(), s});
                return valid != m_validAt.end() && valid->second;
            }
        } else if (tok(i + 1) == "let") {
            return readLets(i, s, depth);
        }
        // (_ BitVec <width>): a plain or indexed literal
        if (!isArray(s)) {
            if (tok(i) == "(" && bound(tok(i + 2))) return false;
            return smtReadLiteral(m_tokens, i, std::atoi(smtToken(m_sort, s + 3).c_str()));
        }
        // Stores into a constant array, read without recursion so a long chain costs no stack
        size_t stores = 0;
        for (; tok(i) == "(" && tok(i + 1) == "store" && !bound("store"); i += 2) ++stores;
        if (stores) {
            if (!read(i, s, depth + 1)) return false;
        } else {
            // ((as const <sort>) <element>)
            for (const char* const token : {"(", "(", "as", "const"}) {
                if (tok(i++) != token) return false;
            }
            if (bound("const")) return false;
            for (size_t k = s; k < m_sortEnds[s]; ++k) {
                if (tok(i++) != m_sort[k]) return false;
            }
            if (tok(i++) != ")" || !read(i, elementSort(s), depth + 1) || tok(i++) != ")") {
                return false;
            }
        }
        for (; stores; --stores) {
            if (!read(i, indexSort(s), depth + 1) || !read(i, elementSort(s), depth + 1)
                || tok(i++) != ")") {
                return false;
            }
        }
        return true;
    }
};

// True if val is a value of an array of sort, as emitType() writes it
static bool smtArrayOfSort(const std::string& val, const std::string& sort) {
    const std::vector<std::string> tokens = smtTokens(val);
    const std::vector<std::string> sortTokens = smtTokens(sort);
    size_t i = 0;
    return VlSMTValueReader{tokens, sortTokens}.read(i, 0, 0) && i == tokens.size();
}

// val must have passed validSMTNum
static void parseSMTNum(int obits, WDataOutP owp, const std::string& val) {
    size_t i = val.find('#') + 1;
    switch (val[i++]) {
    case 'b': _vl_vsss_based(owp, obits, 1, &val[i], 0, val.size() - i); break;
    case 'o': _vl_vsss_based(owp, obits, 3, &val[i], 0, val.size() - i); break;
    default: _vl_vsss_based(owp, obits, 4, &val[i], 0, val.size() - i); break;
    }
}

// The elements val, a model's value of a one-dimensional array of bit-vector indices of
// indexWidth (at most 32) bits and elements of elementWidth bits, sets: the value of each
// index stored, the outermost store of an index winning as in the array, and the constant
// array's element for the others. Read as solvers write one, stores into a constant array
// through lets naming any part of it or any value in it: each let must bind a name of its
// own, so a name stands for one term, followed once. False for any other form, such as a
// function as-array, or a value that is no literal of its width.
static bool smtArrayStores(const std::string& val, int indexWidth, int elementWidth,
                           std::unordered_map<IData, std::string>& storesr,
                           std::string& defaultr) {
    const std::vector<std::string> tokens = smtTokens(val);
    std::ostringstream sort;
    sort << "(Array (_ BitVec " << indexWidth << ") (_ BitVec " << elementWidth << "))";
    const std::vector<std::string> sortTokens = smtTokens(sort.str());
    size_t end = 0;
    // Of the sort, with every name it uses bound, so the walk below needs no checks of its own
    if (!VlSMTValueReader{tokens, sortTokens}.read(end, 0, 0) || end != tokens.size()) {
        return false;
    }
    const std::vector<size_t> ends = smtTermEnds(tokens);
    const auto tok = [&](size_t i) -> const std::string& { return smtToken(tokens, i); };
    std::unordered_map<std::string, size_t> bound;  // Let name -> where its term starts
    for (size_t i = 0; i + 1 < tokens.size(); ++i) {
        if (tok(i) != "(" || tok(i + 1) != "let") continue;
        for (size_t b = i + 3; tok(b) == "("; b = ends[b]) {
            if (!bound.emplace(tok(b + 1), b + 2).second) return false;
        }
    }
    // Where the term a name stands for starts, through names bound to names, or npos for a
    // chain longer than the names bound. Each name is then bound to where its chain ends, so
    // a chain is followed once.
    const auto resolve = [&](size_t i) {
        std::vector<std::string> chain;
        for (auto it = bound.find(tok(i)); tok(i) != "(" && it != bound.end();
             it = bound.find(tok(i))) {
            if (chain.size() > bound.size()) return std::string::npos;
            chain.push_back(tok(i));
            i = it->second;
        }
        for (const std::string& name : chain) bound[name] = i;
        return i;
    };
    // The literal of width bits a scalar term at i stands for, through names and lets, and
    // written as binary if indexed; false if there is none
    const auto literalAt = [&](size_t i, int width, std::string& literalr) {
        for (i = resolve(i); i != std::string::npos && tok(i) == "(" && tok(i + 1) == "let";) {
            i = resolve(ends[i + 2]);  // Its term, after its bindings
        }
        if (i == std::string::npos) return false;
        literalr = tok(i);
        if (literalr == "(") literalr += tok(i + 1) + ' ' + tok(i + 2) + ' ' + tok(i + 3) + ')';
        return smtLiteralOfWidth(literalr, static_cast<size_t>(width));
    };
    std::string index;
    std::string value;
    for (size_t i = 0;;) {
        i = resolve(i);
        if (i == std::string::npos) return false;
        if (tok(i + 1) == "let") {
            i = ends[i + 2];  // Its term, after its bindings
        } else if (tok(i + 1) == "store") {
            const size_t indexAt = ends[i + 2];
            const bool literals = literalAt(indexAt, indexWidth, index)
                                  && literalAt(ends[indexAt], elementWidth, value);
            if (!literals) return false;
            IData key = 0;
            parseSMTNum(indexWidth, WDataOutP::external(&key), index);
            storesr.emplace(key, value);  // Kept if an outer store set the index already
            i += 2;
        } else {
            // ((as const <sort>) <element>)
            return literalAt(ends[i + 1], elementWidth, defaultr);
        }
    }
}

void VlRandomVar::set(const std::string& idx, const std::string& val) const {
    VlWide<VL_WQ_WORDS_E> qowp;
    VL_SET_WQ(qowp, 0ULL);
    WDataOutP owp = qowp;
    const int obits = width();
    VlWide<VL_WQ_WORDS_E> qiwp;
    VL_SET_WQ(qiwp, 0ULL);
    if (!idx.empty()) parseSMTNum(64, qiwp, idx);
    const int nidx = qiwp[0];
    if (obits > VL_QUADSIZE) owp = WDataOutP::external(reinterpret_cast<EData*>(datap(nidx)));
    parseSMTNum(obits, owp, val);

    if (obits <= VL_BYTESIZE) {
        CData* const p = static_cast<CData*>(datap(nidx));
        *p = VL_CLEAN_II(obits, obits, owp[0]);
    } else if (obits <= VL_SHORTSIZE) {
        SData* const p = static_cast<SData*>(datap(nidx));
        *p = VL_CLEAN_II(obits, obits, owp[0]);
    } else if (obits <= VL_IDATASIZE) {
        IData* const p = static_cast<IData*>(datap(nidx));
        *p = VL_CLEAN_II(obits, obits, owp[0]);
    } else if (obits <= VL_QUADSIZE) {
        QData* const p = static_cast<QData*>(datap(nidx));
        *p = VL_CLEAN_QQ(obits, obits, VL_SET_QW(owp));
    } else {
        _vl_clean_inplace_w(obits, owp);
    }
}

void VlRandomizerState::randomConstraint(std::ostream& os, VlRNG& rngr, int bits,
                                         const std::vector<std::string>* layerVarsp) {
    // layerVarsp scopes sampling to the current phase's own layer, so a
    // phased solve's diversity constraint can't be built entirely out of a
    // later phase's (still-unsolved) variable instead of this one's.
    std::vector<const VlRandomVar*>& vars = m_randomConstraintVars;
    vars.clear();
    int varBits = 0;
    if (layerVarsp) {
        for (const auto& name : *layerVarsp) {
            // buildSolveLayers() only ever adds a name after confirming it names a variable
            const VlRandomVar* const varp = solveBeforeVarp(name);
            assert(varp);
            vars.push_back(varp);
            varBits += varp->totalWidth();
        }
    } else {
        for (const auto& var : m_vars) {
            vars.push_back(var.second.get());
            varBits += var.second->totalWidth();
        }
    }

    if (varBits == 0) {
        // Nothing to sample (e.g. a still-unsized queue/dynamic array, in a
        // layer or the whole class) -- tautology instead of the degenerate
        // empty-operand expression the loop below would otherwise build.
        os << "(= #b1 #b1)";
        return;
    }
    const IData hash = VL_RANDOM_RNG_I(rngr) & ((1 << bits) - 1);
    os << "(= #b";
    for (int i = bits - 1; i >= 0; i--) os << (VL_BITISSET_I(hash, i) ? '1' : '0');
    if (bits > 1) os << " (concat";
    for (int i = 0; i < bits; ++i) {
        IData varBitsLeft = varBits;
        IData varBitsWant = (varBits + 1) / 2;
        if (varBits > 2) os << " (bvxor";
        for (const auto& varp : vars) {  // LCOV_EXCL_BR_LINE - reservoir-sampling below
                                         // always forces its last pick before exhausting vars
            for (int j = 0; j < varp->totalWidth(); j++, varBitsLeft--) {
                const bool doEmit = (VL_RANDOM_RNG_I(rngr) % varBitsLeft) < varBitsWant;
                if (doEmit) {
                    varp->emitExtract(os, j);
                    if (--varBitsWant == 0) break;
                }
            }
            if (varBitsWant == 0) break;
        }
        if (varBits > 2) os << ')';
    }
    if (bits > 1) os << ')';
    os << ')';
}

size_t VlRandomizerState::hashConstraints(const std::vector<std::string>& extras) const {
    size_t h = 0;
    for (size_t i = 0; i < m_constraints.size(); ++i) {
        h ^= std::hash<std::string>{}(m_constraints[i]) + 0x9e3779b9 + (h << 6) + (h >> 2);
        // The tables it calls, as its text names them but does not hold them
        h ^= m_constraintTablesHash[i] + 0x9e3779b9 + (h << 6) + (h >> 2);
    }
    for (const auto& c : extras) {
        h ^= std::hash<std::string>{}(c) + 0x9e3779b9 + (h << 6) + (h >> 2);
    }
    for (const auto& var : m_vars) {
        h ^= std::hash<std::string>{}(var.first) + 0x9e3779b9 + (h << 6) + (h >> 2);
        h ^= std::hash<int>{}(var.second->width()) + 0x9e3779b9 + (h << 6) + (h >> 2);
        h ^= std::hash<int>{}(var.second->dimension()) + 0x9e3779b9 + (h << 6) + (h >> 2);
    }
    // Keys are one per array element, so a resized queue gets a different hash; and an
    // element's indices, so an associative array holding other keys does (see emitKeySets)
    for (const auto& elem : m_arr_vars) {
        h ^= std::hash<std::string>{}(elem.first.first) + 0x9e3779b9 + (h << 6) + (h >> 2);
        h ^= std::hash<int>{}(elem.first.second) + 0x9e3779b9 + (h << 6) + (h >> 2);
        for (const IData index : elem.second->m_indices) {
            h ^= std::hash<IData>{}(index) + 0x9e3779b9 + (h << 6) + (h >> 2);
        }
    }
    // The reads through non-rand class handles, whose values and storage are not in the text
    for (const Candidate& cand : m_candidates) {
        h ^= std::hash<std::string>{}(cand.value) + 0x9e3779b9 + (h << 6) + (h >> 2);
        h ^= std::hash<const void*>{}(cand.datap) + 0x9e3779b9 + (h << 6) + (h >> 2);
    }
    return h;
}

std::string VlRandomizerState::constraintsKey(const std::vector<std::string>& extras) const {
    std::string key;
    // Each part with its length, so no two lists of parts give one key
    const auto add = [&key](const std::string& part) {
        key += std::to_string(part.size());
        key += ':';
        key += part;
    };
    for (size_t i = 0; i < m_constraints.size(); ++i) {
        add(m_constraints[i]);
        add(std::to_string(m_constraintTablesHash[i]));
    }
    add("");
    for (const auto& c : extras) add(c);
    add("");
    for (const auto& var : m_vars) {
        add(var.first);
        add(std::to_string(var.second->width()) + ' ' + std::to_string(var.second->dimension()));
    }
    add("");
    for (const auto& elem : m_arr_vars) {
        add(elem.first.first);
        std::string indices = std::to_string(elem.first.second);
        for (const IData index : elem.second->m_indices) indices += ' ' + std::to_string(index);
        add(indices);
    }
    add("");
    for (const Candidate& cand : m_candidates) {
        add(cand.value);
        add(std::to_string(reinterpret_cast<uintptr_t>(cand.datap)));
    }
    return key;
}

// The solver term of element j of var, which keys the used values of a randc variable, as
// each element of a randc array cycles on its own (IEEE 1800-2023 18.4)
static std::string randcElementTerm(const VlRandomVar& var, int j) {
    std::ostringstream termOs;
    var.emitElement(termOs, j);
    return termOs.str();
}

// The SMT literal of value val of a randc element of width w < 64, as recordRandcValues records
// it by VlRandomVar::emitConcreteValue
static std::string randcLiteral(uint64_t val, int w) {
    std::string literal = "#b";
    for (int i = w - 1; i >= 0; --i) literal += ((val >> i) & 1) ? '1' : '0';
    return literal;
}

// Restart the cycle of each randc var whose constraints changed (IEEE 1800-2023 18.4.2): those
// naming it or the array it is an element of, the uniqueness constraints, and its own
// registration, or keep it if keep. While its rand_mode is off its value is state in their text,
// so its cycle is paused rather than compared.
void VlRandomizerState::restartChangedRandc(const std::vector<std::string>& extras, bool keep) {
    const auto mix
        = [](size_t& hr, size_t value) { hr ^= value + 0x9e3779b9 + (hr << 6) + (hr >> 2); };
    // Per name the constraints give, the hash of their texts and of the tables they call, for
    // the var of that name, and of only the names of those constraints, for the elements of the
    // array of that name: the text of a constraint on an array holds the state values of every
    // element, so only which constraints name the array tells that those on an element changed.
    // In name order, so that each var combines those of its names in one order.
    std::map<std::string, std::pair<size_t, size_t>> nameHashes;
    // Of each constraint, the reads through non-rand class handles it has (see candidate()),
    // as their values and storage are not in its text
    std::vector<size_t> candidateHashes(m_constraints.size(), 0);
    for (const Candidate& cand : m_candidates) {
        if (cand.constraint >= candidateHashes.size()) continue;
        mix(candidateHashes[cand.constraint], std::hash<std::string>{}(cand.value));
        mix(candidateHashes[cand.constraint], std::hash<const void*>{}(cand.datap));
    }
    for (size_t i = 0; i < m_constraints.size(); ++i) {
        const size_t beginj = i ? m_constraintVarEnds[i - 1] : 0;
        size_t textHash = std::hash<std::string>{}(m_constraints[i]);
        mix(textHash, m_constraintTablesHash[i]);
        mix(textHash, candidateHashes[i]);
        size_t namesHash = 0;
        for (size_t j = beginj; j < m_constraintVarEnds[i]; ++j) {
            mix(namesHash, std::hash<std::string>{}(m_constraintVarNames[j]));
        }
        for (size_t j = beginj; j < m_constraintVarEnds[i]; ++j) {
            std::pair<size_t, size_t>& entryr = nameHashes[m_constraintVarNames[j]];
            mix(entryr.first, textHash);
            mix(entryr.second, namesHash);
        }
    }
    std::vector<const std::string*> names;  // The randc vars, in name order
    for (const std::string& name : m_randcVarNames) names.push_back(&name);
    const auto lowerBound = [&](const std::string& key) {
        return std::lower_bound(
            names.begin(), names.end(), key,
            [](const std::string* namep, const std::string& keyr) { return *namep < keyr; });
    };
    std::vector<size_t> hashes(names.size(), 0);
    for (const auto& nameHash : nameHashes) {
        const auto it = lowerBound(nameHash.first);
        if (it != names.end() && **it == nameHash.first) {
            mix(hashes[it - names.begin()], nameHash.second.first);
        }
        // An element of an array is registered as "<arrayName>.<index>.<field>"
        const std::string prefix = nameHash.first + '.';
        for (auto elemIt = lowerBound(prefix);
             elemIt != names.end() && (*elemIt)->compare(0, prefix.size(), prefix) == 0;
             ++elemIt) {
            mix(hashes[elemIt - names.begin()], nameHash.second.second);
        }
    }
    // One copy of the elements registered, which all the arrays read
    std::shared_ptr<const ArrayInfoMap> arrVarsp;
    for (size_t k = 0; k < names.size(); ++k) {
        const auto varIt = m_vars.find(*names[k]);
        if (varIt == m_vars.end() || isFrozenVar(*names[k], *varIt->second)) continue;
        const VlRandomVar& var = *varIt->second;
        for (const std::string& extra : extras) mix(hashes[k], std::hash<std::string>{}(extra));
        mix(hashes[k], std::hash<int>{}(var.width()));
        mix(hashes[k], std::hash<int>{}(var.dimension()));
        if (var.dimension() > 0) {
            // The elements of a randc array, by their keys as VlRandomArrayVarTemplate::datap()
            // finds them, so a resized array gets a different hash
            int elements = 0;
            while (m_arr_vars.count({*names[k], elements})) ++elements;
            mix(hashes[k], std::hash<int>{}(elements));
        }
        const auto inserted = m_randcConstraintHashes.emplace(*names[k], hashes[k]);
        if (inserted.second || inserted.first->second == hashes[k]) continue;
        inserted.first->second = hashes[k];
        if (keep) continue;
        // The elements registered for this solve, not those of the last one
        if (var.dimension() > 0) {
            if (!arrVarsp) arrVarsp = std::make_shared<const ArrayInfoMap>(m_arr_vars);
            var.setArrayInfo(arrVarsp);
        }
        for (int j = 0; j < var.elementCount(); ++j) {
            m_randcUsedValues.erase(randcElementTerm(var, j));
        }
    }
}

void VlRandomizerState::randcTerms(const std::string& name,
                                   std::vector<std::string>& termsr) const {
    termsr.clear();
    const auto varIt = m_vars.find(name);
    const VlRandomVar* const varp = varIt == m_vars.end() ? nullptr : varIt->second.get();
    // The elements of an array as registered, as a solve's declarations set them, since this also
    // runs before the declarations of a solve
    if (varp && varp->dimension() > 0) {
        varp->setArrayInfo(std::make_shared<const ArrayInfoMap>(m_arr_vars));
    }
    const int elements = varp ? varp->totalWidth() / varp->width() : 0;
    for (int j = 0; j < elements; ++j) termsr.push_back(randcElementTerm(*varp, j));
}

void VlRandomizerState::randc_static_from(const VlRandomizerState& other) {
    std::vector<std::string> terms;
    for (const std::string& name : m_randcStaticNames) {
        const auto hashIt = other.m_randcConstraintHashes.find(name);
        if (hashIt != other.m_randcConstraintHashes.end()) {
            m_randcConstraintHashes[name] = hashIt->second;
        } else {
            m_randcConstraintHashes.erase(name);
        }
        randcTerms(name, terms);
        for (const std::string& term : terms) {
            const auto usedIt = other.m_randcUsedValues.find(term);
            if (usedIt != other.m_randcUsedValues.end()) {
                m_randcUsedValues[term] = usedIt->second;
            } else {
                m_randcUsedValues.erase(term);
            }
        }
    }
}

void VlRandomizerState::randc_static_to(VlRandomizerState& other) const {
    // After a successful solve. A static randc variable frozen since before its first solve has
    // no recorded state, neither hash nor used values.
    std::vector<std::string> terms;
    for (const std::string& name : m_randcStaticNames) {
        const auto hashIt = m_randcConstraintHashes.find(name);
        if (hashIt != m_randcConstraintHashes.end()) {
            other.m_randcConstraintHashes[name] = hashIt->second;
        } else {
            other.m_randcConstraintHashes.erase(name);
        }
        randcTerms(name, terms);
        for (const std::string& term : terms) {
            const auto usedIt = m_randcUsedValues.find(term);
            if (usedIt != m_randcUsedValues.end()) {
                other.m_randcUsedValues[term] = usedIt->second;
            } else {
                other.m_randcUsedValues.erase(term);
            }
        }
    }
}

// With the solver sampler, a variable that no enabled constraint names, as one whose constraints
// are off (IEEE 1800-2023 18.9), would get the value the solver picks for a free variable, which
// its seed need not randomize (z3 gives 0). Its values are drawn here instead, as those of a
// variable in no constraint are, see checkFree. Not those of randc, rand_mode off and array size
// variables, which keep their own rules, nor of an enum, whose values are constrained.
VlRandomizerState::FreeElements VlRandomizerState::freeElements() const {
    FreeElements elements;
    if (!solverSamples() || m_checkOnly) return elements;
    std::unordered_set<std::string> named{m_constraintVarNames.begin(),
                                          m_constraintVarNames.end()};
    named.insert(m_softVarNames.begin(), m_softVarNames.end());
    named.insert(m_distPickVarNames.begin(), m_distPickVarNames.end());
    named.insert(m_sizeVars.begin(), m_sizeVars.end());
    named.insert(m_randcVarNames.begin(), m_randcVarNames.end());
    for (const auto& domain : m_enumDomains) named.insert(domain.first);
    for (const auto& group : m_uniqueArrays) {
        named.insert(group.second.begin(), group.second.end());
    }
    for (const auto& pair : m_solveBefore) {
        named.insert(pair.first.name);
        named.insert(pair.second.name);
    }
    // A read by its object is named by its constraint. So is the variable of its storage (see
    // candidate()).
    std::unordered_set<const void*> namedData;
    for (const Candidate& cand : m_candidates) {
        if (cand.objp) namedData.insert(cand.datap);
    }
    const auto arrVarsp = std::make_shared<const ArrayInfoMap>(m_arr_vars);
    for (const auto& var : m_vars) {
        if (named.count(var.first) || isFrozenVar(var.first, *var.second)) continue;
        if (var.second->dimension() == 0 && namedData.count(var.second->datap(0))) continue;
        if (var.second->dimension() > 0) var.second->setArrayInfo(arrVarsp);
        for (int j = 0; j < var.second->elementCount(); ++j) {
            elements.emplace_back(var.second.get(), j);
        }
    }
    return elements;
}

// Check the constraints asserted, each of the elements tied to a random value by an assumption
// literal. The constraints decide still: elements whose values conflict with them, as members
// of objects in an array a constraint names by the array, are left to the solver, for a few
// unsat cores at most, as each check names every element left. The session must produce unsat
// assumptions.
VlSolverStatus VlRandomizerState::checkFree(VlRNG& rngr, VlSolverSession& sess,
                                            const FreeElements& elements, RelaxLift& lift,
                                            const std::function<void()>& rebuild)
    VL_REQUIRES(sess.m_mutex) {
    std::iostream& os = sess.os();
    // After checks cut short since the relaxation, at level 0 at once (see relaxedEnd)
    if (sess.cut() && sess.liftDepth() >= 0) return checkLevel0(sess, lift, rebuild);
    // Of a flat solve whose hard constraints this call found slow, at level 0 at once: z3's
    // incremental solver is the slower on them, as the checks cut short showed
    if (elements.empty() && !sess.modelHolds() && (sess.liftDepth() >= 0 || lift.bounded)
        && lift.direct) {
        lift.bounded = false;
        return checkLevel0(sess, lift, rebuild);
    }
    if (elements.empty() && !sess.modelHolds() && (sess.liftDepth() >= 0 || lift.bounded)) {
        // The check after a relaxation: first in a scope, by z3's incremental solver, under
        // the usual limit, then, if cut short, without one at level 0 of the session built
        // again, by z3's other solver. Either solver can take hundreds of times longer than
        // the other on a check; bounding the first bounds what a check costs when the other
        // decides it
        if (sess.liftDepth() >= 0) {
            sess.popTo(sess.liftDepth());
            sess.push();
            for (const std::string& kept : lift.kept) os << "(assert (= #b1 " << kept << "))\n";
        }
        lift.bounded = false;
        // The usual limit, or, of a later phase, the one sized from the work of the hard
        // constraints alone if the call found them slow
        sess.limitChecks(std::max(boundedLimit(), m_relaxRaised));
        os << "(check-sat)\n";
        const VlSolverStatus status = sess.readStatus();
        const bool cut = status == VlSolverStatus::UNKNOWN && sess.limited();
        sess.limitChecks(0);
        if (!cut) return status;
        return checkLevel0(sess, lift, rebuild);
    }
    // The members tied to random values, after a relaxation of slow hard constraints under the
    // usual limit, and, if cut short, at level 0 of the session built again: tied by assertions,
    // as assumptions there leave the check to z3's incremental solver, and, if one conflicts,
    // by assumptions, without a limit, as without the relaxation (see relaxedChecks)
    int bounded = elements.empty() ? -1 : relaxedChecks(sess, lift);
    std::vector<std::string> ties;  // Each element's tie
    std::vector<bool> dropped(elements.size(), false);
    const auto declare = [&]() VL_REQUIRES(sess.m_mutex) {
        for (size_t k = 0; k < ties.size(); ++k) {
            os << "(declare-fun __Va" << k << " () Bool)\n";
            os << "(assert (= __Va" << k << ' ' << ties[k] << "))\n";
        }
    };
    // At level 0 of the session built again, the ties not dropped asserted: true with the
    // check's status in statusr, unless they conflict; then the session is built again for
    // checks of them by assumptions
    const auto tiedLevel0 = [&](VlSolverStatus& statusr) VL_REQUIRES(sess.m_mutex) {
        unlimitedLevel0(sess, lift, rebuild);
        for (size_t k = 0; k < ties.size(); ++k) {
            if (!dropped[k]) os << "(assert " << ties[k] << ")\n";
        }
        os << "(check-sat)\n";
        statusr = sess.readStatus();
        if (statusr != VlSolverStatus::UNSAT) return true;
        unlimitedLevel0(sess, lift, rebuild);
        declare();
        return false;
    };
    for (size_t k = 0; k < elements.size(); ++k) {
        const VlRandomVar& var = *elements[k].first;
        std::string value(var.width(), '0');
        IData bits = 0;
        for (int b = 0; b < var.width(); ++b) {
            if (!(b & VL_SIZEBITS_I)) bits = VL_RANDOM_RNG_I(rngr);
            if (VL_BITISSET_I(bits, b & VL_SIZEBITS_I)) value[var.width() - 1 - b] = '1';
        }
        std::ostringstream tie;
        tie << "(= ";
        var.emitElement(tie, elements[k].second);
        tie << " #b" << value << ')';
        ties.push_back(tie.str());
    }
    VlSolverStatus tied = VlSolverStatus::UNKNOWN;
    declare();
    for (int round = 0; round < freeDropRounds; ++round) {
        std::ostringstream assumed;
        for (size_t k = 0; k < elements.size(); ++k) {
            if (!dropped[k]) assumed << " __Va" << k;
        }
        if (assumed.str().empty()) break;
        os << "(check-sat-assuming (" << assumed.str() << "))\n";
        const VlSolverStatus status = sess.readStatus();
        if (status != VlSolverStatus::UNSAT) {
            if (!relaxedEnd(sess, lift, bounded, status)) return status;
            if (tiedLevel0(tied)) return tied;
            bounded = -1;
            round = -1;
            continue;
        }
        // None when the constraints conflict without the values
        bool more = false;
        for (const int k : readUnsatAssumptions(sess)) {
            if (static_cast<size_t>(k) < elements.size() && !dropped[k]) {
                dropped[k] = true;
                more = true;
            }
        }
        if (!more) break;
    }
    // The last check of the soft constraints' relaxation, if nothing was written since, holds
    // the same assertions: its model is valid, and reused
    if (sess.modelHolds()) return VlSolverStatus::SAT;
    os << "(check-sat)\n";
    const VlSolverStatus status = sess.readStatus();
    if (relaxedEnd(sess, lift, bounded, status)) return checkLevel0(sess, lift, rebuild);
    return status;
}

VlSolverStatus VlRandomizerState::checkLevel0(VlSolverSession& sess, const RelaxLift& lift,
                                              const std::function<void()>& rebuild)
    VL_REQUIRES(sess.m_mutex) {
    unlimitedLevel0(sess, lift, rebuild);
    sess.os() << "(check-sat)\n";
    return sess.readStatus();
}

int VlRandomizerState::relaxedChecks(VlSolverSession& sess, const RelaxLift& lift)
    VL_REQUIRES(sess.m_mutex) {
    const int depth = sess.liftDepth();
    if (depth < 0) {
        // After checks of them limited before: so are these
        if (!lift.bounded) return -1;
        sess.limitChecks(std::max(boundedLimit(), m_relaxRaised));
        return sess.depth();
    }
    sess.popTo(depth);
    sess.push();
    for (const std::string& kept : lift.kept) sess.os() << "(assert (= #b1 " << kept << "))\n";
    if (!m_relaxSlowHard) return -1;
    sess.limitChecks(std::max(boundedLimit(), m_relaxRaised));
    return depth;
}

bool VlRandomizerState::relaxedEnd(VlSolverSession& sess, RelaxLift& lift, int level,
                                   VlSolverStatus status) VL_REQUIRES(sess.m_mutex) {
    if (level < 0) return false;
    const bool cut = status == VlSolverStatus::UNKNOWN && sess.limited();
    sess.limitChecks(0);
    if (cut) sess.deferLift(level);
    lift.bounded = !cut;
    return cut;
}

// The values the randc element of a solver term may not take in this solve, or nullptr if none
const std::set<std::string>*
VlRandomizerState::randcExcludedValues(const std::string& term) const {
    if (m_randcSuppressed.count(term)) return nullptr;
    const auto usedIt = m_randcUsedValues.find(term);
    return usedIt == m_randcUsedValues.end() ? nullptr : &usedIt->second;
}

bool VlRandomizerState::emitRandcExclusions(std::ostream& os) const {
    bool excluded = false;
    for (const auto& name : m_randcVarNames) {
        const auto varIt = m_vars.find(name);
        // A frozen var is state, its cycle paused (IEEE 1800-2023 18.4.2, 18.8)
        if (varIt == m_vars.end() || isFrozenVar(name, *varIt->second)) continue;
        const VlRandomVar& var = *varIt->second;
        for (int j = 0; j < var.elementCount(); ++j) {
            const std::string term = randcElementTerm(var, j);
            const std::set<std::string>* const usedp = randcExcludedValues(term);
            if (!usedp) continue;
            excluded = true;
            for (const std::string& val : *usedp) {
                os << "(assert (not (=" << term << ' ' << val << ")))\n";
            }
        }
    }
    return excluded;
}

static uint64_t readVarValueU64(const void* datap, int width) {
    if (width <= VL_BYTESIZE) return *static_cast<const CData*>(datap);
    if (width <= VL_SHORTSIZE) return *static_cast<const SData*>(datap);
    if (width <= VL_IDATASIZE) return *static_cast<const IData*>(datap);
    if (width <= VL_QUADSIZE) return *static_cast<const QData*>(datap);
    return 0;
}

void VlRandomizerState::recordRandcValues() {
    // Only the final solve, of the final function-call solve round, picks the values
    if (funcPreRound() || m_sizeSolve) return;
    for (const std::string& term : m_randcSuppressed) m_randcUsedValues.erase(term);
    for (const auto& name : m_randcVarNames) {
        const auto varIt = m_vars.find(name);
        if (varIt == m_vars.end() || isFrozenVar(name, *varIt->second)) continue;
        const VlRandomVar& var = *varIt->second;
        for (int j = 0; j < var.elementCount(); ++j) {
            std::ostringstream val;
            var.emitConcreteValue(val, j);
            m_randcUsedValues[randcElementTerm(var, j)].insert(val.str());
        }
    }
}

// Restart the randc elements probed, by their __Vr<i> literals, if the exclusions of none of them
// can hold. Else, if refining, take out those whose exclusions hold in the solver's model and
// probe the others again.
bool VlRandomizerState::restartUnheldRandc(VlSolverSession& sess, std::vector<bool> probed,
                                           bool refine, std::vector<bool>& restartr)
    VL_REQUIRES(sess.m_mutex) {
    std::iostream& os = sess.os();
    while (true) {
        std::ostringstream literals;
        for (size_t i = 0; i < probed.size(); ++i) {
            if (probed[i]) literals << " __Vr" << i;
        }
        os << "(push 1)\n(assert (or false" << literals.str() << "))\n(check-sat)\n";
        const VlSolverStatus status = sess.readStatus();
        if (status == VlSolverStatus::UNSAT) break;
        if (status != VlSolverStatus::SAT) return false;
        if (!refine) {
            os << "(pop 1)\n";
            return true;
        }
        os << "(get-value (" << literals.str() << "))\n";
        // ((__Vr<i> true|false) ...), the literals of the exclusions that hold true
        std::string reply;
        if (!sess.readSExpr(reply)) return false;
        os << "(pop 1)\n";
        std::set<std::string> held;
        std::istringstream is{reply};
        char c = 0;
        is >> c;
        while (is >> c && c == '(') {
            const std::string literal = readSMTTerm(is);
            if (readSMTLastTerm(is) == "true") held.insert(literal);
        }
        bool dropped = false;
        bool any = false;
        for (size_t i = 0; i < probed.size(); ++i) {
            const bool holds = probed[i] && held.count("__Vr" + std::to_string(i));
            dropped = dropped || holds;
            probed[i] = probed[i] && !holds;
            any = any || probed[i];
        }
        // A model holds one of them at least, unless the reply was garbled
        if (!dropped) return false;
        if (!any) return true;
    }
    os << "(pop 1)\n";
    for (size_t i = 0; i < probed.size(); ++i) restartr[i] = restartr[i] || probed[i];
    return true;
}

// After a solve unsatisfiable with randc exclusions, as cycles are exhausted: the cycles to
// restart (m_randcSuppressed), so that the exclusions of the others hold together. Of an element
// independent of the others they do unless its cycle is exhausted. The session holds the
// constraints with no exclusions, and is reset after.
bool VlRandomizerState::restartExhaustedRandc(VlSolverSession& sess) VL_REQUIRES(sess.m_mutex) {
    std::iostream& os = sess.os();
    std::vector<std::string> terms;  // Terms with exclusions, the i-th one's hold if __Vr<i>
    std::vector<const std::set<std::string>*> useds;  // Their used values
    for (const auto& name : m_randcVarNames) {
        const auto varIt = m_vars.find(name);
        if (varIt == m_vars.end() || isFrozenVar(name, *varIt->second)) continue;
        const VlRandomVar& var = *varIt->second;
        const int w = var.width();
        for (int j = 0; j < var.elementCount(); ++j) {
            const std::string term = randcElementTerm(var, j);
            const std::set<std::string>* const usedp = randcExcludedValues(term);
            if (!usedp) continue;
            os << "(declare-fun __Vr" << terms.size() << " () Bool)\n";
            os << "(assert (= __Vr" << terms.size();
            // Listing the few values left lets the solver refute an exhausted cycle by
            // propagation
            if (w < 64 && (1ULL << w) - usedp->size() < usedp->size()) {
                os << " (or false";
                for (uint64_t val = 0; val < (1ULL << w); ++val) {
                    if (usedp->count(randcLiteral(val, w))) continue;
                    os << " (=" << term << " (_ bv" << val << ' ' << w << "))";
                }
            } else {
                os << " (and true";
                for (const std::string& val : *usedp) {
                    os << " (not (=" << term << ' ' << val << "))";
                }
            }
            os << ")))\n";
            terms.push_back(term);
            useds.push_back(usedp);
        }
    }
    std::vector<bool> restart(terms.size(), false);
    const std::vector<bool> all(terms.size(), true);
    // First all of them, as cycles in phase exhaust together
    if (!restartUnheldRandc(sess, all, false, restart)) return false;
    while (std::count(restart.begin(), restart.end(), false)) {
        os << "(check-sat-assuming (";
        for (size_t i = 0; i < terms.size(); ++i) {
            if (!restart[i]) os << " __Vr" << i;
        }
        os << "))\n";
        const VlSolverStatus status = sess.readStatus();
        if (status == VlSolverStatus::SAT) break;
        if (status != VlSolverStatus::UNSAT) return false;
        // An element whose exclusions alone cannot hold has its cycle exhausted; one of several
        // that cannot hold together restarts
        const std::vector<int> core = readUnsatAssumptions(sess);
        const size_t first = core.empty() ? terms.size() : static_cast<size_t>(core[0]);
        // A garbled reply may name no literal assumed, so the loop would not end
        if (first >= terms.size() || restart[first]) return false;
        restart[first] = true;
        if (core.size() > 1) continue;
        // Cycles in phase with it, as they used the same values, are likely exhausted too
        std::vector<bool> same(terms.size(), false);
        bool any = false;
        for (size_t i = 0; i < terms.size(); ++i) {
            same[i] = !restart[i] && *useds[i] == *useds[first];
            any = any || same[i];
        }
        if (any && !restartUnheldRandc(sess, same, true, restart)) return false;
    }
    for (size_t i = 0; i < terms.size(); ++i) {
        if (restart[i]) m_randcSuppressed.insert(terms[i]);
    }
    sess.reset();
    return true;
}

void VlRandomizerState::pin_frozen_prefix(const std::string& prefix) {
    // The array elements registered, read in place, not copied
    const std::shared_ptr<const ArrayInfoMap> arrVarsp{std::shared_ptr<const ArrayInfoMap>{},
                                                       &m_arr_vars};
    // The names extending prefix are contiguous in m_vars, so each call reads only those
    for (auto it = m_vars.lower_bound(prefix);
         it != m_vars.end() && it->first.compare(0, prefix.size(), prefix) == 0; ++it) {
        const VlRandomVar& var = *it->second;
        // Not the object's own scalars, which the compiler pins by name
        if (!var.dimension() && it->first.find('.', prefix.size()) == std::string::npos) continue;
        std::ostringstream os;
        if (!var.dimension()) {
            os << "(__Vbv (= " << it->first << ' ';
            var.emitConcreteValue(os, 0);
            os << "))";
        } else {
            // Each element of an array, its own or a held object's
            const std::shared_ptr<const ArrayInfoMap> prevp = var.m_arrVarsRefp;
            var.setArrayInfo(arrVarsp);
            const int elements = var.elementCount();
            os << "(__Vbv (and true";
            for (int j = 0; j < elements; ++j) {
                os << " (=";
                var.emitElement(os, j);
                os << ' ';
                var.emitConcreteValue(os, j);
                os << ')';
            }
            os << "))";
            var.setArrayInfo(prevp);
            if (!elements) continue;
        }
        pin_frozen(it->first, os.str());
    }
}

bool VlRandomizerState::isFrozenVar(const std::string& name, const VlRandomVar& var) const {
    if (!var.randModeIdxNone()) {
        const VlQueue<CData>* const modep
            = m_staticVars.count(name) ? m_static_randmodep : m_randmodep;
        // modep is never null in practice, the fallthrough matches the return below
        if (VL_UNCOVERABLE(!modep)) return isDisabledName(name);
        if (!modep->at(var.randModeIdx())) return true;
    }
    // Struct/nested members are disabled via m_disabledVars.
    // They have no randModeIdx of their own.
    return isDisabledName(name) || m_unnamedMembers.count(name) != 0;
}

bool VlRandomizerState::isDisabledName(const std::string& name) const {
    if (m_disabledVars.empty()) return false;
    if (m_disabledVars.count(name)) return true;
    // A member of a disabled variable, by its name, so m_disabledVars holds only the names
    // disabled, not the members registered now or before
    size_t pos = name.rfind('.');
    if (pos == std::string::npos || !pos) return false;
    std::string prefix = name;
    for (; pos != std::string::npos && pos; pos = name.rfind('.', pos - 1)) {
        prefix.resize(pos);
        if (m_disabledVars.count(prefix)) return true;
    }
    return false;
}

// A member of a struct with no rand or randc member is solved when a constraint names it,
// but is registered with the solver for every variable of its struct type; so a member no
// constraint of this randomizer names, by its id, is state in its solve
void VlRandomizerState::findUnnamedMembers() {
    m_unnamedMembers.clear();
    for (const auto& pair : m_nonRandMembers) {
        if (!m_namedMemberIds.count(pair.second)) m_unnamedMembers.insert(pair.first);
    }
}

bool VlRandomizerState::hasFrozenVar() const {
    // A disabled var may be another class's static, with no rand_mode in this class
    const bool mayBeFrozen = m_randmodep || m_static_randmodep || !m_disabledVars.empty()
                             || !m_unnamedMembers.empty();
    if (!mayBeFrozen) return false;
    for (const auto& var : m_vars) {
        if (isFrozenVar(var.first, *var.second)) return true;
    }
    return false;
}

void VlRandomizerState::hideUnnamedFrozen(
    std::map<std::string, std::shared_ptr<const VlRandomVar>>& hiddenr) {
    // A solve-before ordering reads the values of its layers through their names, an element
    // of an array by a name of its own
    if (m_heldLookups.empty() || !m_solveBefore.empty()) return;
    // The variables the constraints name whatever their rand_mode, as the compiler lists them
    std::unordered_set<std::string> named{m_constraintVarNames.begin(),
                                          m_constraintVarNames.end()};
    named.insert(m_softVarNames.begin(), m_softVarNames.end());
    named.insert(m_distPickVarNames.begin(), m_distPickVarNames.end());
    for (const auto& unique : m_uniqueArrays) {
        named.insert(unique.second.begin(), unique.second.end());
    }
    for (const auto& pin : m_frozenPins) named.insert(pin.first);
    for (const std::string& name : m_heldLookups) {
        const auto it = m_vars.find(name);
        if (it == m_vars.end() || !isFrozenVar(name, *it->second) || named.count(name)
            || m_randcVarNames.count(name) || m_sizeVars.count(name)) {
            continue;
        }
        hiddenr.emplace(name, it->second);
        m_vars.erase(it);
    }
}

bool VlRandomizerState::next_check_only(VlRNGReseeds& rngr) { return nextRandomize(rngr, true); }

bool VlRandomizerState::next(VlRNGReseeds& rngr) {
    InlineCall* const callp = inlineCallp();
    if (callp) callp->kept.clear();
    const bool ok = nextRandomize(rngr, false);
    if (callp && ok) ++callp->solves;
    return ok;
}

bool VlRandomizerState::next_size(VlRNGReseeds& rngr) {
    const bool ok = nextRandomize(rngr, false, true);
    InlineCall* const callp = inlineCallp();
    if (callp && ok) ++callp->solves;
    return ok;
}

void VlRandomizerState::setSolved(const VlRandomVar& var, const std::string& idx,
                                  const std::string& value) {
    var.set(idx, value);
    InlineCall* const callp = inlineCallp();
    if (callp && callp->names.count(var.name())) callp->kept.emplace_back(var.name(), idx, value);
}

void VlRandomizerState::inline_vars_begin() {
    InlineCall& callr = *inlineCallp();
    callr.before.clear();
    for (const auto& var : m_vars) callr.before.insert(var.second);
    callr.hardNames = m_constraintVarNames.size();
}

void VlRandomizerState::inline_vars_end() {
    InlineCall& callr = *inlineCallp();
    for (const auto& var : m_vars) {
        if (!callr.before.count(var.second)) {
            callr.added.insert(var.first);
            callr.names.insert(var.first);
        }
    }
    callr.before.clear();
    for (size_t i = callr.hardNames; i < m_constraintVarNames.size(); ++i) {
        callr.names.insert(m_constraintVarNames[i]);
    }
}

void VlRandomizerState::release_inline(bool ok) {
    const InlineCall& callr = s_inlineCalls.back();
    if (ok) {
        const auto arrVarsp = std::make_shared<const ArrayInfoMap>(m_arr_vars);
        for (const auto& kept : callr.kept) {
            const VlRandomVar& varr = *m_vars.at(std::get<0>(kept));
            if (varr.dimension() > 0) varr.setArrayInfo(arrVarsp);
            varr.set(std::get<1>(kept), std::get<2>(kept));
        }
    }
    for (const std::string& name : callr.added) m_vars.erase(name);
    s_inlineCalls.pop_back();
}

// Bytes of an element of var, whole, as set() writes it
static size_t elemBytes(const VlRandomVar& var) {
    const int w = var.width();
    return w <= VL_BYTESIZE    ? sizeof(CData)
           : w <= VL_SHORTSIZE ? sizeof(SData)
           : w <= VL_IDATASIZE ? sizeof(IData)
           : w <= VL_QUADSIZE  ? sizeof(QData)
                               : VL_WORDS_I(w) * sizeof(EData);
}

// Append the name and the bytes of all elements of var to valuesr
void VlRandomizerState::keepValues(const VlRandomVar& var, KeptValues& valuesr) {
    const size_t bytes = elemBytes(var);
    std::string values;
    for (int j = 0; j < var.elementCount(); ++j) {
        values.append(static_cast<const char*>(var.datap(j)), bytes);
    }
    valuesr.emplace_back(var.name(), std::move(values));
}

void VlRandomizerState::keepVars(KeptValues& valuesr) const {
    // Not those with rand_mode off, which the solve does not set and callbacks may change or
    // free (IEEE 1800-2023 18.8)
    const auto arrVarsp = std::make_shared<const ArrayInfoMap>(m_arr_vars);
    for (const auto& var : m_vars) {
        if (isFrozenVar(var.first, *var.second)) continue;
        if (var.second->dimension() > 0) var.second->setArrayInfo(arrVarsp);
        keepValues(*var.second, valuesr);
    }
}

void VlRandomizerState::setValues(const KeptValues& values) const {
    // Through the storage registered last, as arrays resized since may have moved, by element
    // position, skipping the elements an array no longer holds, and the variables no longer
    // registered: those of an object a callback detached, whose handle it set to null
    for (const auto& kept : values) {
        const auto it = m_vars.find(kept.first);
        if (it == m_vars.end()) continue;
        const VlRandomVar& var = *it->second;
        const size_t bytes = elemBytes(var);
        for (size_t j = 0; j < kept.second.size() / bytes; ++j) {
            void* datap;
            if (var.dimension() > 0) {
                const auto elemIt = m_arr_vars.find({kept.first, static_cast<int>(j)});
                if (elemIt == m_arr_vars.end()) continue;
                datap = elemIt->second->m_datap;
            } else {
                datap = var.datap(0);
            }
            std::memcpy(datap, kept.second.data() + j * bytes, bytes);
        }
    }
}

void VlRandomizerState::keep_solution() {
    keepVars(m_solution);
    // And the elements of the arrays sampled natively, which the solve does not register
    for (const void* const keyp : m_nativeOrder) {
        m_solutionNative.push_back(m_nativeArrays.at(keyp).keep());
    }
}

void VlRandomizerState::restore_solution() {
    setValues(m_solution);
    m_solution.clear();
    for (const std::function<void()>& setp : m_solutionNative) setp();
    m_solutionNative.clear();
}

void VlRandomizerState::keep_prior() {
    // Once per call: later function-call solve rounds must not overwrite it
    if (m_prior.empty()) {
        keepVars(m_prior);
        m_priorRandc = m_randcUsedValues;
    }
}

void VlRandomizerState::end_prior(bool ok) {
    // A failed call leaves the values and the randc cycles (IEEE 1800-2023 18.6.3)
    if (!ok) {
        setValues(m_prior);
        m_randcUsedValues.swap(m_priorRandc);
    }
    m_prior.clear();
    m_priorRandc.clear();
}

void VlRandomizerState::keepRoundValues(const VlRandomVar& var) {
    if (funcPreRound() && m_roundKept.insert(var.name()).second) {
        keepValues(var, m_roundValues);
    }
}

// Normalize a union without changing its set of legal values. Weights are only
// used by the original dist buckets, never by the intersected membership domains.
VlRandomizerState::FastRanges VlRandomizerState::fastUnion(FastRanges ranges) {
    std::sort(ranges.begin(), ranges.end(),
              [](const FastRange& a, const FastRange& b) { return a.lo < b.lo; });
    FastRanges result;
    for (const FastRange& range : ranges) {
        if (!result.empty()
            && (result.back().hi == std::numeric_limits<QData>::max()
                || range.lo <= result.back().hi + 1)) {
            result.back().hi = std::max(result.back().hi, range.hi);
        } else {
            result.push_back({range.lo, range.hi, 1, 1});
        }
    }
    return result;
}

// b is a sorted, disjoint membership domain.
VlRandomizerState::FastRanges VlRandomizerState::fastIntersect(const FastRanges& a,
                                                               const FastRanges& b) {
    FastRanges result;
    for (const FastRange& range : a) {
        auto it = std::lower_bound(b.begin(), b.end(), range.lo,
                                   [](const FastRange& r, QData lo) { return r.hi < lo; });
        for (; it != b.end() && it->lo <= range.hi; ++it) {
            result.push_back({std::max(range.lo, it->lo), std::min(range.hi, it->hi), range.weight,
                              range.scale});
        }
    }
    return result;
}

VlRandomizerState::FastRanges VlRandomizerState::fastSubtract(const FastRanges& a,
                                                              const FastRanges& b) {
    FastRanges result;
    for (const FastRange& range : a) {
        QData lo = range.lo;
        bool left = true;  // Whether values from lo on remain
        for (const FastRange& cut : b) {
            if (cut.hi < lo || cut.lo > range.hi) continue;
            if (cut.lo > lo) result.push_back({lo, cut.lo - 1, range.weight, range.scale});
            if (cut.hi >= range.hi) {
                left = false;
                break;
            }
            lo = cut.hi + 1;
        }
        if (left) result.push_back({lo, range.hi, range.weight, range.scale});
    }
    return result;
}

// Uniform bounded draws without modulo bias. The finite 64-bit bound is
// nonzero. This does not touch the solver or the thread's global RNG.
static QData vl_fastBelow(VlRNG& rngr, QData bound) {
    const QData threshold = -bound % bound;
    QData value;
    do { value = VL_RANDOM_RNG_Q(rngr); } while (value < threshold);
    return value % bound;
}

// High 64 bits of the 128-bit product a * b.
static QData vl_fastMulHi(QData a, QData b) {
    const QData mask = VL_MASK_Q(VL_IDATASIZE);
    const QData low = (a & mask) * (b & mask);
    const QData mid1 = (a >> VL_IDATASIZE) * (b & mask);
    const QData mid2 = (a & mask) * (b >> VL_IDATASIZE);
    const QData carry = ((low >> VL_IDATASIZE) + (mid1 & mask) + (mid2 & mask)) >> VL_IDATASIZE;
    return (a >> VL_IDATASIZE) * (b >> VL_IDATASIZE) + (mid1 >> VL_IDATASIZE)
           + (mid2 >> VL_IDATASIZE) + carry;
}

// Binary digits of a 128-bit numerator divided by a 64-bit divisor, most
// significant first: the numerator's remaining bits, then fraction bits.
struct VlFastQuotient final {
    QData hi = 0;  // Numerator bits not yet consumed, left-aligned
    QData lo = 0;
    QData divisor = 1;
    QData remainder = 0;
    bool nextBit() {
        const QData in = hi >> (VL_QUADSIZE - 1);
        hi = (hi << 1) | (lo >> (VL_QUADSIZE - 1));
        lo <<= 1;
        // remainder * 2 + in >= divisor, without overflow
        const bool carry = remainder >= divisor - remainder - in;
        remainder = carry ? remainder - (divisor - remainder - in) : 2 * remainder + in;
        return carry;
    }
    bool isZero() const { return !(hi | lo | remainder); }
    // Significant bits in the unconsumed numerator
    int bits() const {
        return hi ? VL_QUADSIZE + static_cast<int>(VL_MOSTSETBITP1_Q(hi))
                  : static_cast<int>(VL_MOSTSETBITP1_Q(lo));
    }
    // Consume count < 2 * VL_QUADSIZE numerator bits that are zero
    void shiftLeft(int count) {
        if (count >= VL_QUADSIZE) {
            hi = lo << (count - VL_QUADSIZE);
            lo = 0;
        } else {
            // Two right shifts avoid an undefined shift by VL_QUADSIZE when count is 0
            hi = (hi << count) | ((lo >> (VL_QUADSIZE - 1 - count)) >> 1);
            lo <<= count;
        }
    }
};

// One dist item's feasible values, a contiguous span of ranks in the domain.
// Its mass, massCount * weight / divisor, is scaled into whole units plus, when
// the scaled mass is not whole, a final unit accepted with probability equal
// to the fraction whose binary digits remain in fraction.
struct VlFastBucket final {
    QData first = 0;  // Rank of the first feasible value
    QData count = 0;  // Number of feasible values
    QData massCount = 0;  // Values the mass counts, feasible or not; 0 is 2^64
    QData weight = 0;
    QData divisor = 0;
    QData units = 0;
    QData end = 0;  // Cumulative units, including any final partial unit
    VlFastQuotient fraction{};
};

static constexpr QData s_fastMax = std::numeric_limits<QData>::max();

// Exact integer masses over the least common denominator, when they fit.
static QData vl_fastExactMasses(std::vector<VlFastBucket>& buckets) {
    QData denominator = 1;
    for (const VlFastBucket& bucket : buckets) {
        QData a = denominator;
        QData b = bucket.divisor;
        while (b) {
            const QData remainder = a % b;
            a = b;
            b = remainder;
        }
        const QData factor = bucket.divisor / a;
        if (factor > s_fastMax / denominator) return 0;
        denominator *= factor;
    }
    QData total = 0;
    for (VlFastBucket& bucket : buckets) {
        const QData scale = denominator / bucket.divisor;
        if (bucket.weight > s_fastMax / scale) return 0;
        const QData weight = bucket.weight * scale;
        if (!bucket.massCount || bucket.massCount > s_fastMax / weight) return 0;
        bucket.units = bucket.massCount * weight;
        if (bucket.units > s_fastMax - total) return 0;
        total += bucket.units;
        bucket.end = total;
    }
    return total;
}

// Masses scaled by a common power of two when no 64-bit common denominator
// exists. Long division of each 128-bit massCount * weight by the divisor gives
// its whole scaled units; the remaining quotient digits are the fraction of
// its final unit. With every mass below 2^maxBits, the shift keeps the total
// below 2^63 + buckets and the largest mass at least 2^60 / buckets units.
static QData vl_fastScaledMasses(std::vector<VlFastBucket>& buckets) {
    // Every mass < 2^maxBits; buckets is nonempty (asserted in fastSample)
    int maxBits = std::numeric_limits<int>::min();
    for (VlFastBucket& bucket : buckets) {
        VlFastQuotient& fraction = bucket.fraction;
        fraction = bucket.massCount
                       ? VlFastQuotient{vl_fastMulHi(bucket.massCount, bucket.weight),
                                        bucket.massCount * bucket.weight, bucket.divisor}
                       : VlFastQuotient{bucket.weight, 0, bucket.divisor};
        const int bits = fraction.bits() - static_cast<int>(VL_MOSTSETBITP1_Q(bucket.divisor)) + 1;
        maxBits = std::max(maxBits, bits);
    }
    // At least -2 * VL_QUADSIZE, as maxBits <= 2 * VL_QUADSIZE and buckets.size() < 2^63
    const int shift = 63 - maxBits - static_cast<int>(VL_MOSTSETBITP1_Q(buckets.size()));
    QData total = 0;
    for (VlFastBucket& bucket : buckets) {
        VlFastQuotient& fraction = bucket.fraction;
        // The quotient digits weighing at least 2^-shift are the whole units.
        // Leading zero numerator bits add nothing, so skip them directly.
        int digits = 2 * VL_QUADSIZE + shift;
        const int skip = std::min(digits, 2 * VL_QUADSIZE - fraction.bits());
        fraction.shiftLeft(skip);
        for (bucket.units = 0, digits -= skip; digits; --digits) {
            bucket.units = 2 * bucket.units + fraction.nextBit();
        }
        total += bucket.units + !fraction.isZero();
        bucket.end = total;
    }
    return total;
}

// True with probability equal to the binary fraction whose digits fraction yields.
static bool vl_fastBernoulli(VlRNG& rngr, VlFastQuotient fraction) {
    while (true) {
        QData bits = VL_RANDOM_RNG_Q(rngr);
        for (int i = 0; i < VL_QUADSIZE; ++i, bits <<= 1) {
            const bool digit = fraction.nextBit();
            if (digit != static_cast<bool>(bits >> (VL_QUADSIZE - 1))) return digit;
        }
    }
}

bool VlRandomizerState::fastSample(VlRNG& rngr, const FastRanges& domain,
                                   const FastConstraint* distp, QData& valuer) {
    // A full, single power-of-two range has an unbiased procedural pick already.
    // Reuse it without an extra draw, preserving width-independent global RNG use.
    if (distp && distp->hasProposal && distp->ranges.size() == 1 && domain.size() == 1
        && domain[0].lo == distp->ranges[0].lo && domain[0].hi == distp->ranges[0].hi) {
        const QData count = domain[0].hi - domain[0].lo + 1;
        if (count && !(count & (count - 1)) && distp->proposal >= domain[0].lo
            && distp->proposal <= domain[0].hi) {
            valuer = distp->proposal;
            return true;
        }
    }
    // Number the legal values in order. Each dist item then covers one span of
    // ranks, however many domain ranges it crosses.
    std::vector<QData> prefix;
    prefix.reserve(domain.size() + 1);
    prefix.push_back(0);
    for (const FastRange& range : domain) {
        const QData count = range.hi - range.lo + 1;
        // Disjoint, non-adjacent ranges total 2^64 values only as one full range
        if (!count) return false;
        prefix.push_back(prefix.back() + count);
    }
    std::vector<VlFastBucket> buckets;
    if (distp) {
        // Rank of key, given the first domain range that does not end before key
        const auto rankAt = [&](FastRanges::const_iterator it, QData key, bool inclusive) {
            const QData before = prefix[it - domain.begin()];
            return it != domain.end() && key >= it->lo ? before + (key - it->lo) + inclusive
                                                       : before;
        };
        const auto endsBefore = [](const FastRange& r, QData key) { return r.hi < key; };
        buckets.reserve(distp->ranges.size());
        for (const FastRange& range : distp->ranges) {
            const auto loIt = std::lower_bound(domain.begin(), domain.end(), range.lo, endsBefore);
            const auto hiIt = loIt == domain.end() || range.hi <= loIt->hi
                                  ? loIt
                                  : std::lower_bound(loIt, domain.end(), range.hi, endsBefore);
            const QData first = rankAt(loIt, range.lo, false);
            const QData count = rankAt(hiIt, range.hi, true) - first;
            if (!count) continue;
            // IEEE 1800-2023 18.5.3 weighs an item as a whole, counting values other
            // constraints exclude; 1800-2017 18.5.4 weighs each surviving value.
            if (distp->rangeMass) {
                buckets.push_back({first, count, range.scale, range.weight, 1});
            } else {
                buckets.push_back({first, count, count, range.weight, range.scale});
            }
        }
        assert(!buckets.empty());  // The domain is a subset of the retained dist's union
    } else {
        buckets.push_back({0, prefix.back(), prefix.back(), 1, 1});
    }
    QData total = vl_fastExactMasses(buckets);
    if (!total) total = vl_fastScaledMasses(buckets);
    // Only a final partial unit can reject, below B^2 / 2^60 of proposals
    while (true) {
        const QData pick = vl_fastBelow(rngr, total);
        const auto it = std::upper_bound(buckets.begin(), buckets.end(), pick,
                                         [](QData p, const VlFastBucket& b) { return p < b.end; });
        const QData unit = pick - (it == buckets.begin() ? 0 : (it - 1)->end);
        QData offset;
        if (unit < it->units) {
            // Whole units map in order onto the feasible values when they divide
            // evenly among them; otherwise the value is drawn separately.
            offset = (it->units % it->count) ? vl_fastBelow(rngr, it->count)
                                             : unit / (it->units / it->count);
        } else {
            if (!vl_fastBernoulli(rngr, it->fraction)) continue;
            offset = vl_fastBelow(rngr, it->count);
        }
        const QData rank = it->first + offset;
        const size_t i = std::upper_bound(prefix.begin(), prefix.end(), rank) - prefix.begin() - 1;
        valuer = domain[i].lo + (rank - prefix[i]);
        return true;
    }
}

// A hard singleton view fixes exactly those physical bits. It does not
// consume probability mass or silently pin any bits outside that view.
bool VlRandomizerState::fastPinned(const FastConstraint& constraint) {
    return !constraint.isSoft && !constraint.isDist && !constraint.isEnum
           && constraint.ranges.size() == 1 && constraint.ranges[0].lo == constraint.ranges[0].hi;
}

bool VlRandomizerState::fastView(FastDomain& domain) {
    // Of a variable wider than 64 bits, its low 64 bits, the others zero; one described past
    // them takes the interval of its whole width instead (see fastDomains)
    const int width = std::min(domain.varp->width(), VL_QUADSIZE);
    const QData physicalMask = VL_MASK_Q(width);
    if (!domain.viewWidth) {
        const QData freeMask = physicalMask & ~domain.pinMask;
        if (!freeMask) {
            domain.viewWidth = width;
        } else {
            const QData first = freeMask & -freeMask;
            domain.viewLsb = VL_COUNTONES_Q(first - 1);
            const QData shifted = freeMask >> domain.viewLsb;
            if (shifted & (shifted + 1)) return false;  // More than one free window
            domain.viewWidth = VL_COUNTONES_Q(shifted);
        }
    }
    const QData mask = VL_MASK_Q(domain.viewWidth);
    const QData viewMask = mask << domain.viewLsb;
    const QData outside = physicalMask & ~viewMask;
    if ((domain.pinMask & outside) != outside) return false;
    const QData inside = domain.pinMask & viewMask;
    if (inside && inside != viewMask) return false;  // Gaps need the solver
    if (domain.pinConflict) return true;  // Preserve an empty hard domain
    if (inside) {
        QData value = (domain.pinBits >> domain.viewLsb) & mask;
        if (domain.isSigned) value ^= QData{1} << (domain.viewWidth - 1);
        domain.ranges.push_back({value, value, 1, 1});
    } else {
        domain.ranges.push_back({0, mask, 1, 1});
    }
    return true;
}

// Of words least significant first, of one count, whether a is less than b
static bool fastWideLess(const std::vector<EData>& a, const std::vector<EData>& b) {
    for (size_t i = a.size(); i-- > 0;) {
        if (a[i] != b[i]) return a[i] < b[i];
    }
    return false;
}

// A value uniform from lo to hi, as words least significant first: lo and a draw of the bits of
// hi - lo, drawn again while past it (IEEE 1800-2023 18.5.9)
static std::vector<EData> fastWideSample(VlRNG& rngr, const std::vector<EData>& lo,
                                         const std::vector<EData>& hi) {
    const size_t words = lo.size();
    std::vector<EData> span(words);
    EData borrow = 0;
    for (size_t i = 0; i < words; ++i) {
        const QData diff = static_cast<QData>(hi[i]) - lo[i] - borrow;
        span[i] = static_cast<EData>(diff);
        borrow = (diff >> VL_EDATASIZE) ? 1 : 0;
    }
    size_t top = words;
    while (top && !span[top - 1]) --top;
    std::vector<EData> value(words, 0);
    if (top) {
        EData topMask = span[top - 1];  // Its bits up to the most significant set
        for (int shift = 1; shift < VL_EDATASIZE; shift <<= 1) topMask |= topMask >> shift;
        do {
            for (size_t i = 0; i < top; ++i) value[i] = VL_RANDOM_RNG_I(rngr);
            value[top - 1] &= topMask;
            bool past = false;
            for (size_t i = top; i-- > 0;) {
                if (value[i] != span[i]) {
                    past = value[i] > span[i];
                    break;
                }
            }
            if (!past) break;
        } while (true);
    }
    EData carry = 0;
    for (size_t i = 0; i < words; ++i) {
        const QData sum = static_cast<QData>(value[i]) + lo[i] + carry;
        value[i] = static_cast<EData>(sum);
        carry = static_cast<EData>(sum >> VL_EDATASIZE);
    }
    return value;
}

bool VlRandomizerState::fastDomains(std::vector<FastDomain>& domains,
                                    std::unordered_map<void*, size_t>& indices) {
    std::unordered_set<void*> enumNeeded;
    for (const auto& namedVar : m_vars) {
        const VlRandomVar* const varp = namedVar.second.get();
        if (varp->dimension() || varp->width() <= 0) return false;
        // Two symbolic names for one location require the full alias checks.
        if (!indices.emplace(varp->datap(0), domains.size()).second) return false;
        if (m_enumDomains.count(namedVar.first)) enumNeeded.insert(varp->datap(0));
        FastDomain domain;
        domain.varp = varp;
        domains.push_back(std::move(domain));
    }
    for (const FastConstraint& constraint : m_fastConstraints) {
        const auto it = indices.find(constraint.datap);
        if (it == indices.end()) return false;
        FastDomain& domain = domains[it->second];
        if (constraint.width != domain.varp->width() || constraint.viewWidth <= 0
            || constraint.viewLsb < 0
            || constraint.viewLsb > constraint.width - constraint.viewWidth)
            return false;
        // Of a variable wider than 64 bits, only its low 64 bits, as the compiler describes it,
        // and past them the interval of its whole width (see fast_wide_range), never otherwise
        if (VL_UNCOVERABLE(constraint.width > VL_QUADSIZE
                           && (constraint.viewLsb || constraint.viewWidth != VL_QUADSIZE))) {
            return false;  // LCOV_EXCL_LINE
        }
        domain.covered = true;
        if (constraint.isEnum) {
            if (constraint.viewLsb || constraint.viewWidth != constraint.width) return false;
            enumNeeded.erase(constraint.datap);
        }
        if (fastPinned(constraint)) {
            const QData mask = VL_MASK_Q(constraint.viewWidth) << constraint.viewLsb;
            QData bits = constraint.ranges[0].lo;
            if (constraint.isSigned) bits ^= QData{1} << (constraint.viewWidth - 1);
            bits = (bits << constraint.viewLsb) & mask;
            domain.pinConflict |= ((domain.pinBits ^ bits) & domain.pinMask & mask) != 0;
            domain.pinBits = (domain.pinBits & ~mask) | bits;
            domain.pinMask |= mask;
            continue;
        }
        if (domain.viewWidth
            && (domain.viewLsb != constraint.viewLsb || domain.viewWidth != constraint.viewWidth
                || domain.isSigned != constraint.isSigned))
            return false;
        domain.viewLsb = constraint.viewLsb;
        domain.viewWidth = constraint.viewWidth;
        domain.isSigned = constraint.isSigned;
    }
    if (!enumNeeded.empty()) return false;
    for (FastDomain& domain : domains) {
        if (!domain.covered || !fastView(domain)) return false;
    }
    // A variable wider than 64 bits described past its low 64 bits takes the interval of its
    // whole width its constraints, each one interval, leave it
    for (const FastConstraint& constraint : m_fastConstraints) {
        if (!constraint.wide) continue;
        FastDomain& domain = domains[indices[constraint.datap]];
        if (domain.wide) continue;
        const int width = domain.varp->width();
        domain.wide = true;
        domain.wideLo.assign(VL_WORDS_I(width), 0);
        domain.wideHi.assign(VL_WORDS_I(width), ~EData{0});
        domain.wideHi.back() &= VL_MASK_E(width);
    }
    for (const FastConstraint& constraint : m_fastConstraints) {
        FastDomain& domain = domains[indices[constraint.datap]];
        if (domain.wide) {
            // The compiler describes only hard bounds of a wide variable (see newStateRangep)
            if (VL_UNCOVERABLE(constraint.isSoft || constraint.isDist || constraint.isEnum)) {
                return false;  // LCOV_EXCL_LINE
            }
            std::vector<EData> lo(domain.wideLo.size(), 0);
            std::vector<EData> hi(domain.wideLo.size(), 0);
            if (constraint.wide) {
                if (VL_UNCOVERABLE(constraint.wideLo.size() != lo.size())) {
                    return false;  // LCOV_EXCL_LINE
                }
                lo = constraint.wideLo;
                hi = constraint.wideHi;
            } else {
                // Within the low 64 bits, one interval of them, a single value too, of an
                // unsigned variable, else none (see newStateRangep)
                const FastRanges ranges = fastUnion(constraint.ranges);
                if (VL_UNCOVERABLE(ranges.size() > 1 || (domain.isSigned && !ranges.empty()))) {
                    return false;  // LCOV_EXCL_LINE
                }
                if (ranges.empty()) {
                    lo[0] = 1;  // Above hi, so no value
                } else {
                    lo[0] = static_cast<EData>(ranges[0].lo);
                    lo[1] = static_cast<EData>(ranges[0].lo >> VL_EDATASIZE);
                    hi[0] = static_cast<EData>(ranges[0].hi);
                    hi[1] = static_cast<EData>(ranges[0].hi >> VL_EDATASIZE);
                }
            }
            if (fastWideLess(domain.wideLo, lo)) domain.wideLo = std::move(lo);
            if (fastWideLess(hi, domain.wideHi)) domain.wideHi = std::move(hi);
            continue;
        }
        if (constraint.isSoft || fastPinned(constraint)) continue;
        domain.ranges = fastIntersect(domain.ranges, fastUnion(constraint.ranges));
        if (constraint.isDist) {
            if (domain.distp) return false;  // Multiple retained distributions need the solver
            domain.distp = &constraint;
        }
    }
    return true;
}

bool VlRandomizerState::solverSamplesOn() { return solverSamples(); }

void VlRandomizerState::nativeDomain(const NativeArray& array, FastRanges& rangesr,
                                     const FastConstraint*& distpr) {
    rangesr = {{0, VL_MASK_Q(array.width), 1, 1}};
    distpr = nullptr;
    // The compiler proves the hard constraints together satisfiable, see
    // SolverScalarArrayVisitor, so an element never lacks a value
    for (const FastConstraint& item : array.items) {
        if (item.isSoft) continue;
        rangesr = fastIntersect(rangesr, fastUnion(item.ranges));
        if (item.isDist) distpr = &item;
    }
    // IEEE 1800-2023 18.5.13: a soft constraint is kept iff it fits the hard ones and the
    // later softs already kept
    for (auto it = array.items.rbegin(); it != array.items.rend(); ++it) {
        if (!it->isSoft) continue;
        FastRanges intersection = fastIntersect(rangesr, fastUnion(it->ranges));
        if (!intersection.empty()) rangesr = std::move(intersection);
    }
}

void VlRandomizerState::nativeFill(VlRNG& rngr) {
    for (const void* const keyp : m_nativeOrder) {
        const NativeArray& array = m_nativeArrays.at(keyp);
        FastRanges ranges;
        const FastConstraint* distp;
        nativeDomain(array, ranges, distp);
        const QData signBit = array.isSigned ? QData{1} << (array.width - 1) : 0;
        // A full 64-bit range is the one domain fastSample does not number
        const bool full = !distp && ranges.size() == 1 && !ranges[0].lo
                          && ranges[0].hi == VL_MASK_Q(array.width);
        array.fill([&]() {
            QData key = 0;
            if (full) {
                key = VL_RANDOM_RNG_Q(rngr) & VL_MASK_Q(array.width);
            } else {
                fastSample(rngr, ranges, distp, key);
            }
            return key ^ signBit;
        });
    }
}

// Set bits lsb to lsb + width - 1 of the variable of varWidth bits at datap to random values
static void fillRandomBits(VlRNG& rngr, void* datap, int varWidth, int lsb, int width) {
    if (varWidth <= VL_QUADSIZE) {
        const QData mask = VL_MASK_Q(width) << lsb;
        const QData bits = (VL_RANDOM_RNG_Q(rngr) << lsb) & mask;
        if (varWidth <= VL_BYTESIZE) {
            CData& valuer = *static_cast<CData*>(datap);
            valuer = static_cast<CData>((valuer & ~mask) | bits);
        } else if (varWidth <= VL_SHORTSIZE) {
            SData& valuer = *static_cast<SData*>(datap);
            valuer = static_cast<SData>((valuer & ~mask) | bits);
        } else if (varWidth <= VL_IDATASIZE) {
            IData& valuer = *static_cast<IData*>(datap);
            valuer = static_cast<IData>((valuer & ~mask) | bits);
        } else {
            QData& valuer = *static_cast<QData*>(datap);
            valuer = (valuer & ~mask) | bits;
        }
        return;
    }
    EData* const wordsp = static_cast<EData*>(datap);
    for (int word = VL_BITWORD_E(lsb); word <= VL_BITWORD_E(lsb + width - 1); ++word) {
        const int wordLsb = word * VL_EDATASIZE;
        const int lo = std::max(lsb, wordLsb) - wordLsb;
        const int hi = std::min(lsb + width, wordLsb + VL_EDATASIZE) - wordLsb;
        const EData mask = VL_MASK_E(hi - lo) << lo;
        wordsp[word] = (wordsp[word] & ~mask) | (VL_RANDOM_RNG_I(rngr) & mask);
    }
}

// Of a solve with no constraint in force, nothing but the values each variable's type allows is
// asserted (see emitFlat), so the solutions are all combinations of those values and each is
// drawn alone, uniformly (IEEE 1800-2023 18.5.9): an enum's of its values, else of its bits.
// A variable of rand_mode off keeps its value. False, writing nothing, where the solver is
// needed: a constraint, an ordering, a randc or size variable, a function round, or an enum
// whose values are not known here.
bool VlRandomizerState::nextFree(VlRNG& rngr) {
    // Of what the solver asserts besides the domains: the hard and soft constraints, which
    // every read through a handle, fresh constant, guard of a soft constraint and description
    // for the fast paths is of; dist picks; uniqueness; pins of elements of rand_mode off,
    // which isFrozenVar does not see; and what the solver keeps: randc histories, sizes it
    // solves, solve...before layers, function rounds, and its own sampling if asked. The key
    // sets of associative arrays, kept from one setup to the next, assert nothing of the
    // variables but as a constraint reads them.
    if (m_vars.empty() || solverSamples() || !m_constraints.empty() || !m_softConstraints.empty()
        || !m_distPicks.empty() || !m_uniqueArrays.empty() || !m_frozenPins.empty()
        || !m_randcVarNames.empty() || !m_sizeVars.empty() || !m_resized.empty()
        || !m_solveBefore.empty() || !m_funcArgRounds.empty() || m_funcRoundLast) {
        return false;
    }
    // The storage of each element drawn, with its width and its enum's values, if any
    struct FreeDraw final {
        void* datap;
        int width;
        const FastRanges* enump;
    };
    std::vector<FreeDraw> draws;
    draws.reserve(m_vars.size());
    std::shared_ptr<const ArrayInfoMap> arrVarsp;  // One copy, which all the arrays read
    for (const auto& var : m_vars) {
        const VlRandomVar& varr = *var.second;
        if (isFrozenVar(var.first, varr)) continue;
        const FastRanges* enump = nullptr;
        if (m_enumDomains.count(var.first)) {
            const auto it = m_enumRanges.find(var.first);
            if (it == m_enumRanges.end()) return false;
            enump = &it->second;
        }
        if (varr.dimension() > 0) {
            if (!arrVarsp) arrVarsp = std::make_shared<const ArrayInfoMap>(m_arr_vars);
            varr.setArrayInfo(arrVarsp);
        }
        for (int j = 0; j < varr.elementCount(); ++j) {
            draws.push_back(FreeDraw{varr.datap(j), varr.width(), enump});
        }
    }
    for (const FreeDraw& draw : draws) {
        if (!draw.enump) {
            fillRandomBits(rngr, draw.datap, draw.width, 0, draw.width);
            continue;
        }
        // Of an enum of at most 32 bits, as only such have their values (see enum_range)
        QData value = 0;
        fastSample(rngr, *draw.enump, nullptr, value);
        if (draw.width <= VL_BYTESIZE) {
            *static_cast<CData*>(draw.datap) = static_cast<CData>(value);
        } else if (draw.width <= VL_SHORTSIZE) {
            *static_cast<SData*>(draw.datap) = static_cast<SData>(value);
        } else {
            *static_cast<IData*>(draw.datap) = static_cast<IData>(value);
        }
    }
    return true;
}

// The bits no constraint reads are in no solver assertion, so any value of them is a
// solution's whatever the values of the others: they are given uniform random values (IEEE
// 1800-2023 18.5.9), as the spreading of the solution's values may not reach them within its
// checks
void VlRandomizerState::freeFill(VlRNG& rngr) {
    for (const auto& entry : m_freeBits) {
        const auto it = m_vars.find(entry.first);
        if (it == m_vars.end()) continue;
        const VlRandomVar& var = *it->second;
        // Not of a variable the solve keeps, nor whose values the runtime restricts
        if (var.dimension() || isFrozenVar(entry.first, var) || m_randcVarNames.count(entry.first)
            || m_sizeVars.count(entry.first) || m_enumDomains.count(entry.first)) {
            continue;
        }
        keepRoundValues(var);
        for (const auto& range : entry.second) {
            fillRandomBits(rngr, var.datap(0), var.width(), range.first, range.second);
        }
    }
}

bool VlRandomizerState::nativeCheck() const {
    for (const void* const keyp : m_nativeOrder) {
        const NativeArray& array = m_nativeArrays.at(keyp);
        FastRanges ranges = {{0, VL_MASK_Q(array.width), 1, 1}};
        for (const FastConstraint& item : array.items) {
            if (!item.isSoft) ranges = fastIntersect(ranges, fastUnion(item.ranges));
        }
        if (!array.check(ranges)) return false;
    }
    return true;
}

bool VlRandomizerState::fastHolds(const FastConstraint& constraint, const VlRandomVar& var) {
    const int width = var.width();
    QData bits;
    if (width <= VL_BYTESIZE) {
        bits = *static_cast<const CData*>(var.datap(0));
    } else if (width <= VL_SHORTSIZE) {
        bits = *static_cast<const SData*>(var.datap(0));
    } else if (width <= VL_IDATASIZE) {
        bits = *static_cast<const IData*>(var.datap(0));
    } else if (width <= VL_QUADSIZE) {
        bits = *static_cast<const QData*>(var.datap(0));
    } else {
        // Described by its low 64 bits, under a bound holding the others zero; a constraint
        // described past them has no ranges, so holds no value here (see fast_wide_range)
        const EData* const wordsp = static_cast<const EData*>(var.datap(0));
        for (int word = VL_WQ_WORDS_E; word < VL_WORDS_I(width); ++word) {
            if (wordsp[word]) return false;
        }
        bits = (static_cast<QData>(wordsp[1]) << VL_EDATASIZE) | wordsp[0];
    }
    QData key = (bits >> constraint.viewLsb) & VL_MASK_Q(constraint.viewWidth);
    if (constraint.isSigned) key ^= QData{1} << (constraint.viewWidth - 1);
    for (const FastRange& range : constraint.ranges) {
        if (range.lo <= key && key <= range.hi) return true;
    }
    return false;
}

int VlRandomizerState::nextFast(VlRNG& rngr) {
    if (solverSamples() || m_fastDisabled || m_fastConstraints.empty() || m_vars.empty()
        || !m_randcVarNames.empty() || !m_uniqueArrays.empty() || !m_frozenPins.empty()
        || !m_solveBefore.empty() || m_funcRoundLast) {
        return -1;
    }
    std::vector<FastDomain> domains;
    std::unordered_map<void*, size_t> indices;
    if (!fastDomains(domains, indices)) return -1;
    // A variable of rand_mode off keeps its value, which every constraint naming it, each
    // described, must hold; else the solver reports the constraints it fails
    std::vector<bool> frozen(domains.size(), false);
    if (hasFrozenVar()) {
        for (const auto& var : m_vars) {
            if (isFrozenVar(var.first, *var.second)) {
                frozen[indices.at(var.second->datap(0))] = true;
            }
        }
        for (const FastConstraint& constraint : m_fastConstraints) {
            const size_t i = indices.at(constraint.datap);
            if (frozen[i] && !constraint.isSoft && !fastHolds(constraint, *domains[i].varp)) {
                return -1;
            }
        }
    }
    for (const FastDomain& domain : domains) {
        if (domain.ranges.empty() || (domain.wide && fastWideLess(domain.wideHi, domain.wideLo))) {
            // Default-on diagnostics retain the existing solver/source-core path.
            return Verilated::threadContextp()->warnUnsatConstr() ? -1 : 0;
        }
    }
    // IEEE 1800-2023 18.5.13: keep each soft iff it is compatible with the
    // hard domain and the higher-priority softs already retained.
    for (auto it = m_fastConstraints.rbegin(); it != m_fastConstraints.rend(); ++it) {
        if (!it->isSoft || frozen[indices[it->datap]]) continue;
        FastDomain& domain = domains[indices[it->datap]];
        FastRanges intersection = fastIntersect(domain.ranges, fastUnion(it->ranges));
        if (intersection.empty()) continue;
        domain.ranges = std::move(intersection);
        if (it->isDist) {
            if (domain.distp) return -1;
            domain.distp = &*it;
        }
    }
    size_t freeDomains = 0;
    for (size_t i = 0; i < domains.size(); ++i) {
        const FastRanges& ranges = domains[i].ranges;
        // Of a variable described past its low 64 bits, by its interval of its whole width
        const bool free = domains[i].wide ? domains[i].wideLo != domains[i].wideHi
                                          : ranges.size() != 1 || ranges[0].lo != ranges[0].hi;
        if (!frozen[i] && free) ++freeDomains;
    }
    // Every original item is univariate and state-only. One free domain plus
    // independently proved singleton domains needs no coupled solver work.
    if (freeDomains > 1) return -1;
    // Prepare every value before committing any write. Overflow/unsupported sampling
    // falls back without advancing the caller's RNG or changing SV storage.
    VlRNG trialRng = rngr;
    std::vector<QData> values;
    std::vector<std::vector<EData>> wideValues(domains.size());
    for (size_t i = 0; i < domains.size(); ++i) {
        // A variable of rand_mode off keeps its value, written nowhere
        if (frozen[i]) {
            values.push_back(0);
            continue;
        }
        const FastDomain& domain = domains[i];
        if (domain.wide) {
            const int width = domain.varp->width();
            wideValues[i] = fastWideSample(trialRng, domain.wideLo, domain.wideHi);
            // A signed variable's interval is in its order as unsigned, its sign bit flipped
            if (domain.isSigned) {
                wideValues[i][VL_BITWORD_E(width - 1)] ^= EData{1} << VL_BITBIT_E(width - 1);
            }
            values.push_back(0);
            continue;
        }
        QData value = domain.ranges[0].lo;
        const bool pinned = domain.ranges.size() == 1 && value == domain.ranges[0].hi;
        // All 64 bits of a view, the one domain fastSample does not number
        const bool full = domain.viewWidth == VL_QUADSIZE && !domain.distp
                          && domain.ranges.size() == 1 && !value
                          && domain.ranges[0].hi == std::numeric_limits<QData>::max();
        if (full) {
            value = VL_RANDOM_RNG_Q(trialRng);
        } else if (!pinned && !fastSample(trialRng, domain.ranges, domain.distp, value)) {
            return -1;
        }
        if (domain.isSigned) value ^= QData{1} << (domain.viewWidth - 1);
        const QData viewMask = VL_MASK_Q(domain.viewWidth) << domain.viewLsb;
        values.push_back((value << domain.viewLsb) | (domain.pinBits & ~viewMask));
    }
    for (size_t i = 0; i < domains.size(); ++i) {
        if (frozen[i]) continue;
        const VlRandomVar* const varp = domains[i].varp;
        if (varp->width() <= VL_BYTESIZE) {
            *static_cast<CData*>(varp->datap(0)) = values[i];
        } else if (varp->width() <= VL_SHORTSIZE) {
            *static_cast<SData*>(varp->datap(0)) = values[i];
        } else if (varp->width() <= VL_IDATASIZE) {
            *static_cast<IData*>(varp->datap(0)) = values[i];
        } else if (varp->width() <= VL_QUADSIZE) {
            *static_cast<QData*>(varp->datap(0)) = values[i];
        } else {
            const WDataOutP owp = WDataOutP::external(static_cast<EData*>(varp->datap(0)));
            VL_ZERO_W(varp->width(), owp);
            if (domains[i].wide) {
                EData* const wordsp = static_cast<EData*>(varp->datap(0));
                for (size_t word = 0; word < wideValues[i].size(); ++word) {
                    wordsp[word] = wideValues[i][word];
                }
            } else {
                VL_SET_WQ(owp, values[i]);
            }
        }
    }
    rngr = trialRng;
    return 1;
}

// Whether this call spreads its solution; otherwise the solver's own, seeded, is the result
std::string VlRandomizerState::classKey() const {
    // The names of its variables, the same for every object of the class and every call,
    // whichever constraints a randomize() with adds
    std::string key;
    for (const auto& var : m_vars) key += var.first + '\n';
    return key;
}

bool VlRandomizerState::spreads() const { return !solverSamples() && !m_spreadPause.now; }

static constexpr uint64_t ug2MaxBits = 1024;  // Most solver variable bits to sample with UniGen2
static constexpr size_t ug2MoveChecks = 16;  // Most checks of moves of a large space's sample
static constexpr int ug2MoveMinBits = 4;  // Narrowest block of such a move but an element
// A uniqueness group of whole arrays with more elements than this is solved without its
// 'distinct', which a solver bit-blasts into a disequality for each pair of elements, and then
// has only the elements found equal constrained to differ, see refineUnique
static constexpr uint32_t uniqueLazyMinElements = 32;
// Times a lazy uniqueness group's equal elements are constrained before it gets its 'distinct'
// whole
static constexpr int uniqueLazyRounds = 2;

bool VlRandomizerState::nextRandomize(VlRNGReseeds& rngr, bool checkOnly, const bool sizeSolve) {
    // The setup is done, and so is that of the objects merged into it
    resolveObjectReads();
    m_unsat = false;
    m_softUndecided = false;
    m_relaxRaised = 0;
    m_relaxCarried = 0;
    for (const auto& keySet : m_keySets) keySet.second.record(*this);
    // A native array is not solved: checked before the solve, or sampled once it succeeds
    if (checkOnly && !nativeCheck()) return false;
    // A call failing as it could not decide a soft constraint leaves the randc cycles as they
    // were, as it leaves the variables
    const bool softs = !m_softConstraints.empty() && !m_randcVarNames.empty();
    const auto randcUsed = softs ? m_randcUsedValues : decltype(m_randcUsedValues){};
    const auto randcHashes = softs ? m_randcConstraintHashes : decltype(m_randcConstraintHashes){};
    const bool solved = !m_guardedDisables.empty() && !checkOnly && !sizeSolve
                            ? nextGuarded(rngr)
                            : nextSolve(rngr, checkOnly, sizeSolve);
    if (!solved) {
        if (softs && m_softUndecided) {
            m_randcUsedValues = randcUsed;
            m_randcConstraintHashes = randcHashes;
        }
        return false;
    }
    if (!checkOnly && !sizeSolve) {
        nativeFill(rngr);
        freeFill(rngr);
    }
    return true;
}

bool VlRandomizerState::nextSolve(VlRNGReseeds& rngr, bool checkOnly, const bool sizeSolve) {
    // The final solve after a solve of sizes, which pins them
    const bool sizesSolved = m_sizeSolved;
    findUnnamedMembers();
    if (VL_UNLIKELY(failed())) {
        // Each constraint failing so is warned of once
        if (!m_failWarned && s_warnedAt.add(m_failFilename, m_failLinenum)) {
            VL_WARN_MT(m_failFilename, m_failLinenum, "", m_failPending.c_str());
        }
        return false;
    }
    // Check-only, resize and function-round calls retain their original protocols;
    // nextFast checks the values of frozen variables, verifies enum domains and
    // excludes randc.
    // The original setup and callbacks have already run.
    if (!checkOnly && !sizeSolve && !m_sizeSolved) {
        if (nextFree(rngr)) return true;
        const int fastResult = nextFast(rngr);
        if (fastResult >= 0) return fastResult != 0;
    }
    // No rand variables: randomize() still checks the constraints (IEEE 1800-2023 18.11.1)
    if (!checkOnly && m_vars.empty() && m_uniqueArrays.empty() && m_constraints.empty()) {
        return true;
    }
    if (checkOnly && m_vars.empty() && m_constraints.empty()) return true;
    // A uniqueness group short of values fails at once, leaving the values as they were (IEEE
    // 1800-2023 18.6.3); the sizes it counts are those solved
    if (!checkOnly && !sizeSolve && uniqueDomainsUnsat()) return false;
    VlSolverSession& sess = s_solverSession;
    const VerilatedLockGuard lock{sess.m_mutex};
    m_checkOnly = checkOnly;
    m_sizeSolve = sizeSolve;
    // The values the last solve of sizes kept, for a final solve of the same call, and every
    // round of one
    std::map<std::string, std::string> layerValues = std::move(m_sizeLayerValues);
    m_sizeLayerValues.clear();
    if (sizeSolve || checkOnly || m_sizeLayerCall != VlRandomizeCall::stamp()) {
        layerValues.clear();
    } else if (funcPreRound()) {
        m_sizeLayerValues = layerValues;
    }
    m_prePinned.clear();
    m_prePinnedTerms.clear();
    m_prePinAsserts.clear();
    // A large uniqueness group is solved lazily, see refineUnique, unless the solve is of the
    // array sizes or checks the values, randc values a discarded solve would use up, or UniGen2
    // samples the space, which a change of the constraints would restart; a group of nearly as
    // many elements as values for them is so too when its values are drawn, see drawUnique, a
    // pigeonhole for the solver however few its bits
    std::vector<std::pair<uint32_t, uint64_t>> lazy;  // The groups, and their pairs constrained
    const bool lazyOk
        = !checkOnly && !sizeSolve && m_randcVarNames.empty() && !m_uniqueArrays.empty();
    const bool lazyAll = solverBits() > ug2MaxBits;
    // The values of the groups can be drawn if the solve does not choose sizes and has no dist
    // pick, which names no variables, but those of a group a soft constraint or dist could
    // prefer others for not, see preferredGroups
    const bool drawOk = m_distPicks.empty() && (sizesSolved || m_resized.empty());
    const std::unordered_set<uint32_t> preferred
        = drawOk ? preferredGroups() : std::unordered_set<uint32_t>{};
    std::vector<std::string> uniqueExprs;
    size_t groupExprs = 0;  // The leading uniqueExprs, of uniqueness groups
    const auto buildExprs = [&](std::vector<std::pair<uint32_t, uint64_t>>* lazyp) {
        uniqueExprs = buildUniqueExprs(lazyp, !lazyAll, &preferred);
        groupExprs = uniqueExprs.size();
        // pin_frozen() constraints of the variables registered by now
        for (const auto& pin : m_frozenPins) {
            if (m_vars.count(pin.first)) uniqueExprs.push_back(pin.second);
        }
        // The guards of disable_soft_guarded() in the second solve, see nextGuarded
        uniqueExprs.insert(uniqueExprs.end(), m_guardedPins.begin(), m_guardedPins.end());
        addAliasExprs(uniqueExprs);
        // The sizes the elements could not be solved with
        if (sizeSolve) {
            uniqueExprs.insert(uniqueExprs.end(), m_sizeExclusions.begin(),
                               m_sizeExclusions.end());
        }
    };
    buildExprs(lazyOk && (lazyAll || drawOk) ? &lazy : nullptr);

    // Randc exclusion-based cycling: exclude previously used values per randc var.
    // When solver returns unsat (all values exhausted), clear history for new cycle.
    // An earlier function-call solve round has fewer constraints, not changed ones
    if (!m_randcVarNames.empty() && !funcPreRound()) {
        // The final solve continues the history its size solve checked, though the resize
        // changes the hash
        restartChangedRandc(uniqueExprs, std::exchange(m_sizeSolved, false));
    }
    // A solve of the array sizes keeps only the sizes: the elements it holds are those of the old
    // sizes, which the final solve picks again, so it asks none of them to differ. Asked, more
    // old elements than the values they may take would be a pigeonhole a solver takes very long
    // on. The randc history above sees the groups still, as before the final solve.
    if (sizeSolve) {
        uniqueExprs.erase(uniqueExprs.begin(), uniqueExprs.begin() + groupExprs);
        addUniqueSizeBounds(uniqueExprs);
    }

    // Reseeded from outside, so everything cached came from the old seed.
    if (m_ug2.rngReseeds != rngr.reseeds()) {
        m_ug2 = Unigen2State{};
        m_phaseSampleStats.clear();
    }
    if (rngr.saved() || distPauses().rngReseeds != rngr.reseeds()) {
        distPauses() = DistPauses{rngr.reseeds(), {}, {}};
    }

    // Fix the function arguments solved in earlier rounds (IEEE 1800-2023 18.5.11); a solve
    // of the sizes fixes the sizes of arrays only, as it has no elements
    for (const FuncArgRound& argRound : m_funcArgRounds) {
        if (argRound.round >= m_funcRound) continue;
        for (const std::string* const pinp : {&argRound.sizePin, &argRound.pin}) {
            if (pinp->empty() || (sizeSolve && argRound.array && pinp == &argRound.pin)) continue;
            m_constraints.push_back(*pinp);
            m_constraintVarEnds.push_back(m_constraintVarNames.size());  // Names no randc
            m_constraintTablesHash.push_back(0);
        }
    }
    // The values the solve of sizes kept, which the constraints of the elements and the soft
    // constraints may rule out: with soft constraints, tried with them as soft constraints
    // below theirs; else asserted with the constraints, as this call's function arguments
    // are, and dropped if the constraints do not allow them, so that no check is added when
    // they hold
    m_keptLayerPins.clear();
    m_keptLayerPinKept.clear();
    m_keptLayerVars.clear();
    const size_t pinStart = m_constraints.size();
    const auto dropLayerPins = [this, pinStart]() {
        m_constraints.resize(pinStart);
        m_constraintVarEnds.resize(pinStart);
        m_constraintTablesHash.resize(pinStart);
    };
    const bool softPins = !m_softConstraints.empty() || !m_distPicks.empty();
    for (const auto& entry : layerValues) {
        m_keptLayerVars.insert(entry.first);
        std::string pin = "(ite (= " + entry.first + " " + entry.second + ") #b1 #b0)";
        if (softPins) {
            m_keptLayerPins.push_back(std::move(pin));
        } else {
            m_constraints.push_back(std::move(pin));
            m_constraintVarEnds.push_back(m_constraintVarNames.size());
            m_constraintTablesHash.push_back(0);
        }
    }
    bool pinned = !softPins && !layerValues.empty();  // Asserted with the constraints

    // A frozen array the solver is given no text naming keeps its value, unregistered: the
    // solver needs no array logic or values for it (IEEE 1800-2023 18.8)
    std::map<std::string, std::shared_ptr<const VlRandomVar>> hidden;
    hideUnnamedFrozen(hidden);

    // A lazy solve that fails, after an earlier one set values, leaves the values it found
    // (IEEE 1800-2023 18.6.3)
    KeptValues kept;
    if (!lazy.empty()) keepVars(kept);
    // The sizes before the call, for a solve keeping them, see boundSizes. The solve after a
    // solve of sizes has them pinned.
    decltype(m_randcUsedValues) randcUsed;
    m_sizeStarts.clear();
    if (!checkOnly && !sizesSolved && !m_resized.empty()) {
        randcUsed = m_randcUsedValues;
        for (const std::string& name : m_resized) {
            const auto it = m_vars.find(name);
            if (it != m_vars.end() && it->second->width() == VL_IDATASIZE) {
                m_sizeStarts[name] = *static_cast<const IData*>(it->second->datap(0));
            }
        }
    }
    // The elements of the large uniqueness groups drawn distinct, see drawUnique, unless the
    // solve chooses sizes; solved again without them if the other constraints do not allow them
    const VlRNG startRng = rngr;
    const size_t drawStart = uniqueExprs.size();  // The first pin in uniqueExprs
    size_t drawn = 0;  // The pins in uniqueExprs
    const bool quietUnsat = m_quietUnsat;
    if (!lazy.empty() && drawOk) {
        drawn = drawUnique(rngr, lazy, preferred, uniqueExprs);
        m_quietUnsat = m_quietUnsat || drawn;
    }
    bool refined = false;  // A group had only some of its elements constrained to differ
    bool result;
    m_spreadFailed = false;
    m_spreadCut = false;
    sess.beginCall();
    // A check-only call spreads nothing, so leaves the pause as it is
    m_spreadPause.now = !m_checkOnly && m_spreadPause.skips != 0;
    if (m_spreadPause.now) --m_spreadPause.skips;
    bool spreadFailed = false;  // The spreading of a round failed
    for (int round = 0;; ++round) {
        m_uniqueLazy = !lazy.empty();
        m_spreadCut = false;
        // Only the last round's solution is returned, so a spreading failure, or a reply
        // warning held, of a round refineUnique discards is not warned of; it still counts
        // toward the pause of spreading, below
        spreadFailed |= m_spreadFailed || !sess.takeHeldReply().empty();
        m_spreadFailed = false;
        // A solve giving a size over the limit is done again, keeping the sizes the constraints
        // leave unbounded, see boundSizes. The randc values the first one used are not used up,
        // and its spreading, discarded, counts as a discarded round's.
        for (int keep = 0;; ++keep) {
            // Pinned vars make phase ordering moot; skip phased path in check-only.
            if (!m_checkOnly && !m_solveBefore.empty()) {
                result = nextPhased(rngr, sess, uniqueExprs);
            } else {
                result = nextFlat(rngr, sess, uniqueExprs);
            }
            if (!result && pinned && !drawn && m_unsat) {
                dropLayerPins();
                pinned = false;
                m_keptLayerVars.clear();
                m_unsat = false;
                if (!round && !keep) static_cast<VlRNG&>(rngr) = startRng;
                sess.os() << "; size layer pins failed\n";
                --keep;
                continue;
            }
            if (!result && drawn && m_unsat) {
                // The draws do not satisfy the other constraints: solved as without them, the
                // groups drawn refined from now on, from the start as without the draws
                uniqueExprs.erase(uniqueExprs.begin() + drawStart,
                                  uniqueExprs.begin() + drawStart + drawn);
                drawn = 0;
                m_quietUnsat = quietUnsat;
                m_unsat = false;
                if (!round && !keep) static_cast<VlRNG&>(rngr) = startRng;
                sess.os() << "; unique draw failed\n";
                --keep;
                continue;
            }
            if (!result || keep || checkOnly || sizesSolved || !sizeMaybeUnbounded()) break;
            m_randcUsedValues = randcUsed;
            m_keepSizes = true;
            // Of the same constraints, the hard ones not measured again (see relaxHard)
            m_relaxCarried = m_relaxSlowHard ? m_relaxRaised : 0;
            spreadFailed |= m_spreadFailed || !sess.takeHeldReply().empty();
            m_spreadFailed = false;
        }
        m_keepSizes = false;
        if (!result || lazy.empty() || !refineUnique(lazy, round, uniqueExprs, sess, refined)) {
            break;
        }
        if (lazy.empty() && !refined) {
            // Every group got its whole 'distinct' at once: solve as with them from the start,
            // from the random state the call started with, for the same values and work
            buildExprs(nullptr);
            static_cast<VlRNG&>(rngr) = startRng;
        }
    }
    m_uniqueLazy = false;
    m_quietUnsat = quietUnsat;
    m_keptLayerPins.clear();
    m_keptLayerPinKept.clear();
    m_keptLayerVars.clear();
    if (pinned) dropLayerPins();
    if (!result && !kept.empty()) setValues(kept);
    // Only a final solve writes every variable: a size solve or an earlier function-call round
    // leaves values to the solves after it
    if (result && std::exchange(m_persisted, false) && sess.m_persistCheck && !sizeSolve
        && !funcPreRound()) {
        checkPersisted(sess, uniqueExprs);
    }
    m_vars.insert(hidden.begin(), hidden.end());
    // The solution found before the spreading failed satisfies the constraints, so it is
    // returned (IEEE 1800-2023 18.6.3), though less random
    const std::string heldReply = sess.takeHeldReply();
    if (!result && !heldReply.empty()) warnSolverReply(heldReply);
    // The last round's spreading failed, so the solution returned is less random
    const bool lastFailed = m_spreadFailed || !heldReply.empty();
    spreadFailed |= lastFailed;
    if (result && (spreadFailed || m_spreadCut)) {
        if (sess.broke()) {
            // A solver that broke spreading likely breaks again, each time restarted, so later
            // calls do not spread for a while, twice as long after each further break, and
            // keep the solutions of a solver seeded afresh
            m_spreadPause.length
                = m_spreadPause.length ? std::min(2 * m_spreadPause.length, spreadPauseMax) : 1;
            m_spreadPause.skips = m_spreadPause.length;
            if (lastFailed && !m_warnedSpreadBroke) {
                m_warnedSpreadBroke = true;
                VL_WARN_MT(__FILE__, __LINE__, "randomize",
                           "Solver died or replied unreadably while spreading the solution, so "
                           "this randomize() returned it less random, and spreading pauses for "
                           "this object; warned once per object.");
            }
        } else if (m_spreadCut && !lastFailed
                   && sess.m_spreadCutWarned.insert(classKey()).second) {
            VL_WARN_MT(__FILE__, __LINE__, "randomize",
                       "Solver took too long spreading the solution, so this randomize() gave "
                       "the values of the solution found, not spread, those of members in no "
                       "constraint included; warned once per class.");
        } else if (lastFailed && !m_warnedSpreadFailed) {
            m_warnedSpreadFailed = true;
            VL_WARN_MT(__FILE__, __LINE__, "randomize",
                       "Solver failed while spreading the solution, so this randomize() returned "
                       "it less random; warned once per object.");
        }
    } else if (result && !m_checkOnly && !m_spreadPause.now) {
        m_spreadPause.length = 0;
    }
    sess.endCall(result);
    m_ug2.rngReseeds = rngr.reseeds();
    m_checkOnly = false;
    m_sizeSolve = false;
    m_sizeSolved = sizeSolve && result;
    return result;
}

void VlRandomizerState::addAliasExprs(std::vector<std::string>& exprsr) const {
    // A variable or array registered under several names, as through two handles to one
    // object, has one value
    std::unordered_map<const void*, const std::string*> namesByData;
    for (const auto& pair : m_vars) {
        // The storage of a variable, or of the first element an array holds now
        const void* datap = nullptr;
        if (pair.second->dimension()) {
            const auto elemIt = m_arr_vars.find({pair.first, 0});
            if (elemIt == m_arr_vars.end()) continue;
            datap = elemIt->second->m_datap;
        } else {
            datap = pair.second->datap(0);
        }
        const auto it = namesByData.emplace(datap, &pair.first);
        if (it.second) continue;
        const VlRandomVar& firstVar = *m_vars.at(*it.first->second);
        if (!pair.second->scalar() && !firstVar.scalar()) {
            exprsr.push_back(aliasExpr(*it.first->second, pair.first));
            continue;
        }
        // Of an array declared element by element (see elemTerm), each element
        std::ostringstream os;
        os << "(__Vbv (and true";
        for (int j = 0; m_arr_vars.count({pair.first, j}); ++j) {
            os << " (=";
            firstVar.emitElement(os, j);
            pair.second->emitElement(os, j);
            os << ')';
        }
        os << "))";
        exprsr.push_back(os.str());
    }
}

std::string VlRandomizerState::aliasExpr(const std::string& name, const std::string& otherName) {
    return "(__Vbv (= " + name + " " + otherName + "))";
}

// Constrain each lazily solved uniqueness group's elements that the last solve made equal to
// differ, so the next solve does not repeat them, and return whether any were, setting
// refinedr if only some of a group's were. Values are spread over the elements' domain, so a
// solve that made more than one pair equal shows a domain small enough for the next solve to
// make others equal (or values not spread, see solveDiversity): that group, one whose equal
// elements were constrained uniqueLazyRounds times already, or one whose constrained pairs
// would outnumber its elements gets its 'distinct' whole instead, needing no further checks.
// The groups and their elements are taken in order, so a seed gives the same constraints.
bool VlRandomizerState::refineUnique(std::vector<std::pair<uint32_t, uint64_t>>& lazyr, int round,
                                     std::vector<std::string>& exprsr, VlSolverSession& sess,
                                     bool& refinedr) const VL_REQUIRES(sess.m_mutex) {
    bool refined = false;
    const auto arrVarsp = std::make_shared<const ArrayInfoMap>(m_arr_vars);
    for (auto lazyIt = lazyr.begin(); lazyIt != lazyr.end();) {
        // The group's elements, in classes of equal value in order of their first element
        const std::unordered_set<std::string>& group = m_uniqueArrays.at(lazyIt->first);
        std::vector<std::string> names{group.begin(), group.end()};
        std::sort(names.begin(), names.end());
        std::unordered_map<std::string, size_t> classOfValue;
        std::vector<std::vector<std::pair<const VlRandomVar*, int>>> classes;
        uint64_t elements = 0;
        for (const std::string& name : names) {
            const auto varIt = m_vars.find(name);
            if (varIt == m_vars.end()) continue;
            const VlRandomVar& var = *varIt->second;
            var.setArrayInfo(arrVarsp);
            const size_t bytes = elemBytes(var);
            const int count = var.countMatchingElements(*arrVarsp, name);
            for (int j = 0; j < count; ++j) {
                const char* const datap = static_cast<const char*>(var.datap(j));
                const auto it = classOfValue.emplace(std::string{datap, bytes}, classes.size());
                if (it.second) classes.emplace_back();
                classes[it.first->second].emplace_back(&var, j);
            }
            elements += count;
        }
        uint64_t& pairsr = lazyIt->second;  // The pairs constrained so far
        uint64_t pairs = 0;  // The pairs this solve made equal
        std::ostringstream os;
        for (const auto& members : classes) {
            if (members.size() < 2) continue;
            pairs += members.size() * (members.size() - 1) / 2;
            os << "(__Vbv (distinct";
            for (const auto& member : members) member.first->emitElement(os, member.second);
            os << "))";
            exprsr.push_back(os.str());
            os.str("");
        }
        if (!pairs) {
            ++lazyIt;
            continue;
        }
        refined = true;
        pairsr += pairs;
        if (pairs == 1 && round < uniqueLazyRounds && pairsr <= elements) {
            sess.os() << "; unique refinement " << round + 1 << '\n';
            refinedr = true;
            ++lazyIt;
            continue;
        }
        // The whole 'distinct' instead
        sess.os() << "; unique fallback\n";
        os << "(__Vbv (distinct ";
        for (const std::string& name : names) {
            const auto varIt = m_vars.find(name);
            if (varIt != m_vars.end()) varIt->second->emitGetValue(os);
        }
        os << "))";
        exprsr.push_back(os.str());
        lazyIt = lazyr.erase(lazyIt);
    }
    return refined;
}

std::vector<std::string>
VlRandomizerState::buildUniqueExprs(std::vector<std::pair<uint32_t, uint64_t>>* lazyp,
                                    bool fullOnly,
                                    const std::unordered_set<uint32_t>* preferredp) const {
    std::vector<std::string> exprs;
    if (m_uniqueArrays.empty()) return exprs;
    const auto arrVarsp = std::make_shared<const ArrayInfoMap>(m_arr_vars);
    for (const auto& keyArrNames : m_uniqueArrays) {
        uint32_t matchingElementsCount = 0;
        std::ostringstream varsString;

        for (const auto& baseName : keyArrNames.second) {
            const auto it = m_vars.find(baseName);
            if (it == m_vars.end()) continue;
            const VlRandomVar& var = *it->second;
            // Select the elements the array actually holds now, by their own index
            // or key, rather than by ordinal position
            var.setArrayInfo(arrVarsp);
            // 'distinct' needs at least two operands; fewer elements are trivially unique
            matchingElementsCount += var.countMatchingElements(*arrVarsp, baseName);
            var.emitGetValue(varsString);
        }

        if (matchingElementsCount < 2) continue;
        // A large group is solved without its 'distinct', see refineUnique
        if (lazyp && matchingElementsCount > uniqueLazyMinElements
            && (!fullOnly
                || (uniqueNearlyFull(keyArrNames.first, matchingElementsCount)
                    && !(preferredp && preferredp->count(keyArrNames.first))))) {
            lazyp->emplace_back(keyArrNames.first, 0);
            continue;
        }
        std::ostringstream os;
        os << "(__Vbv (distinct " << varsString.str() << "))";
        exprs.push_back(os.str());
    }
    return exprs;
}

// Seed the solver from the object's generator, so a solver-sampled result still
// follows +verilator+seed and the object's random stability.
static void emitSolverSeed(std::ostream& os, VlRNG& rngr) {
    os << "(set-option :random-seed " << (VL_RANDOM_RNG_I(rngr) & 0x7fffffffU) << ")\n";
}

// The runtime's own symbols (these, the __Va<N>, __Vd<N> and __Vr<N> literals and the
// __Vcons<N> labels) use the __V prefix Verilator reserves, so no random variable shares them
void VlRandomizerState::emitDefines(std::ostream& os) const {
    os << "(define-fun __Vbv ((b Bool)) (_ BitVec 1) (ite b #b1 #b0))\n";
    os << "(define-fun __Vbool ((v (_ BitVec 1))) Bool (= #b1 v))\n";
}

// SMT literal of the key of the element 'info' of a one-dimensional associative array. The key
// has the width of its C++ type, whole bytes, recorded by process_key() as one index, or as
// several of 32 bits, most significant first, when wider than 32 bits.
static void emitKeyLiteral(std::ostream& os, const ArrayInfo& info) {
    const size_t width = info.m_idxWidths[0];
    os << "#x";
    for (size_t word = 0; word < std::max<size_t>(width / 32, 1); ++word) {
        const IData value = info.m_indices[word];
        for (int bit = std::min<int>(width, 32) - 4; bit >= 0; bit -= 4) {
            os << "0123456789abcdef"[(value >> bit) & 0xf];
        }
    }
}

void VlRandomizerState::emitKeySets(std::ostream& os) const {
    // A read of an associative array by key '?k', where '?v' is its element in the solver's
    // array and '?d' its default, read for a key the array does not hold (IEEE 1800-2023 7.8.6).
    // The keys are fixed while solving, whatever the array's rand_mode(). '__Vrk_<name>' maps
    // each key to its position, and '__Vka_<name>' each position back to its key, so a key is
    // held when it is the key at its position: two elements per key, and two array reads per
    // array read, which the solver handles as fast as any array read. A chain or tree of tests
    // of the keys was as slow to spread as to search, with many keys.
    for (const auto& keySet : m_keySets) {
        const std::string& name = keySet.first;
        const int keyWidth = keySet.second.keyWidth;
        const int valueWidth = keySet.second.valueWidth;
        int nkeys = 0;
        for (; m_arr_vars.count(generateKey(name, nkeys)); ++nkeys) {
            if (!nkeys) {
                os << "(declare-fun __Vrk_" << name << " () (Array (_ BitVec " << keyWidth
                   << ") (_ BitVec 32)))\n";
                os << "(declare-fun __Vka_" << name << " () (Array (_ BitVec 32) (_ BitVec "
                   << keyWidth << ")))\n";
            }
            const ArrayInfo& info = *m_arr_vars.at(generateKey(name, nkeys));
            os << "(assert (= (select __Vrk_" << name << ' ';
            emitKeyLiteral(os, info);
            os << ") (_ bv" << nkeys << " 32)))\n";
            os << "(assert (= (select __Vka_" << name << " (_ bv" << nkeys << " 32)) ";
            emitKeyLiteral(os, info);
            os << "))\n";
        }
        os << "(define-fun __Vrd_" << name << " ((?k (_ BitVec " << keyWidth << ")) (?v (_ BitVec "
           << valueWidth << ")) (?d (_ BitVec " << valueWidth << "))) (_ BitVec " << valueWidth
           << ") ";
        if (nkeys) {
            os << "(ite (and (bvult (select __Vrk_" << name << " ?k) (_ bv" << nkeys
               << " 32)) (= (select __Vka_" << name << " (select __Vrk_" << name
               << " ?k)) ?k)) ?v ?d)";
        } else {
            os << "?d";
        }
        os << ")\n";
    }
}

// Name of the bits an upper bound leaves the random scalar 'name' (see emitDeclares), within
// the bars of a quoted symbol
static std::string vl_boundedName(const std::string& name) {
    if (!name.empty() && name.back() == '|') return name.substr(0, name.size() - 1) + "__Vub|";
    return name + "__Vub";
}

void VlRandomizerState::upperBound(const void* datap, int bits) {
    const auto pair = m_upperBits.emplace(datap, bits);
    if (!pair.second && bits < pair.first->second) pair.first->second = bits;
}

void VlRandomizerState::emitDeclares(std::ostream& os, bool pinCurrent, bool whole) const {
    for (const std::string& name : m_freshVars) {
        os << "(declare-fun " << name << " () (_ BitVec 32))\n";
    }
    m_scalarElems.clear();
    for (const auto& ghost : m_ghostElems) {
        os << "(declare-fun " << ghost.first << " () (_ BitVec " << ghost.second.m_width << "))\n";
    }
    // One copy of the elements registered, which all the arrays read
    std::shared_ptr<const ArrayInfoMap> arrVarsp;
    // Of the storage of each scalar narrowed, its variables: a bound holds only the one its
    // constraint reads, so storage two variables alias stays whole
    std::unordered_map<const void*, int> aliases;
    if (!whole && !m_upperBits.empty()) {
        for (const auto& var : m_vars) {
            if (!var.second->dimension() && m_upperBits.count(var.second->datap(0))) {
                ++aliases[var.second->datap(0)];
            }
        }
    }
    for (const auto& var : m_vars) {
        if (var.second->dimension() > 0) {
            if (!arrVarsp) arrVarsp = std::make_shared<const ArrayInfoMap>(m_arr_vars);
            var.second->setArrayInfo(arrVarsp);
        }
        if (var.second->scalar()) {
            // Element by element, see elemTerm
            for (int j = 0;; ++j) {
                const auto it = m_arr_vars.find({var.first, j});
                if (it == m_arr_vars.end()) break;
                const std::string name = var.second->elementName(it->second->m_indices);
                os << "(declare-fun " << name << " () (_ BitVec " << var.second->width() << "))\n";
                m_scalarElems[name] = std::make_pair(var.second.get(), it->second);
            }
        } else {
            auto boundIt = whole || var.second->dimension()
                               ? m_upperBits.end()
                               : m_upperBits.find(var.second->datap(0));
            if (boundIt != m_upperBits.end() && aliases.at(boundIt->first) > 1) {
                boundIt = m_upperBits.end();
            }
            const int width = var.second->width();
            if (boundIt != m_upperBits.end() && boundIt->second < width) {
                // All the values the constraints leave it, of fewer bits for the solver to work on
                const int bits = std::max(1, boundIt->second);
                const std::string bitsName = vl_boundedName(var.first);
                os << "(declare-fun " << bitsName << " () (_ BitVec " << bits << "))\n";
                os << "(define-fun " << var.first << " () (_ BitVec " << width
                   << ") ((_ zero_extend " << width - bits << ") " << bitsName << "))\n";
            } else {
                os << "(declare-fun " << var.first << " () ";
                var.second->emitType(os);
                os << ")\n";
            }
        }
        // Pin each var, or each array element, to its current value; an array the constraints
        // name also with its rand_mode() off is then read as state (IEEE 1800-2023 18.8)
        if (pinCurrent
            || (m_pinnedArrays.count(var.first) && isFrozenVar(var.first, *var.second))) {
            const int elements = var.second->dimension() ? var.second->elementCount() : 1;
            for (int j = 0; j < elements; ++j) {
                os << "(assert (=";
                var.second->emitElement(os, j);
                os << ' ';
                var.second->emitConcreteValue(os, j);
                os << "))\n";
            }
        }
        const auto domainIt = m_enumDomains.find(var.first);
        if (domainIt == m_enumDomains.end()) continue;
        for (int j = 0; j < var.second->elementCount(); ++j) {
            os << "(assert (let ((__Ve";
            var.second->emitElement(os, j);
            os << ")) " << domainIt->second << "))\n";
        }
    }
    emitKeySets(os);
    emitChainDefines(os);
    // Variables registered by different paths to the same object, as through two handles to it,
    // are one variable
    std::map<const void*, const VlRandomVar*> scalars;
    for (const auto& var : m_vars) {
        if (var.second->dimension()) continue;
        const auto pair = scalars.emplace(var.second->datap(0), var.second.get());
        if (!pair.second) {
            os << "(assert (= " << pair.first->second->name() << ' ' << var.first << "))\n";
        }
    }
    // The reads through non-rand class handles: of the variable for the same storage, unless
    // its rand_mode is off, else of the value read (see candidate())
    for (const Candidate& cand : m_candidates) {
        const auto it = scalars.find(cand.datap);
        const bool random = it != scalars.end() && it->second->width() == cand.width
                            && !isFrozenVar(it->second->name(), *it->second);
        os << "(define-fun " << cand.name << " () (_ BitVec " << cand.width << ") "
           << (random ? it->second->name() : cand.value) << ")\n";
    }
    // After the variables, which a table may read
    for (size_t j = 0; j < m_tables.size(); ++j) {
        os << "(define-fun " << m_tableNames[j] << ' ' << m_tableHeads[j] << m_tables[j] << ")\n";
    }
}

void VlRandomizerState::table_begin(int indexWidth, int valueWidth, bool positional,
                                    uint8_t needs) {
    m_tableBuilders.push_back(TableBuilder{"((?i (_ BitVec " + std::to_string(indexWidth)
                                               + "))) (_ BitVec " + std::to_string(valueWidth)
                                               + ") ",
                                           indexWidth,
                                           positional,
                                           needs,
                                           {},
                                           {}});
}

void VlRandomizerState::table_entry(const std::string& key, std::string value) {
    m_tableBuilders.back().keys.push_back(key);
    m_tableBuilders.back().values.push_back(std::move(value));
}

// Append to 'body' a test of the bits of '?i' from 'bit' down, choosing among the values at
// positions 'lo' and above
static void appendBitTests(std::string& body, const std::vector<std::string>& values, size_t lo,
                           int bit) {
    while (bit >= 0 && lo + (size_t{1} << bit) >= values.size()) --bit;  // No upper half
    if (bit < 0) {
        body += values[lo];
        return;
    }
    body += "(ite (= ((_ extract " + std::to_string(bit) + ' ' + std::to_string(bit)
            + ") ?i) #b1) ";
    appendBitTests(body, values, lo + (size_t{1} << bit), bit - 1);
    body += ' ';
    appendBitTests(body, values, lo, bit - 1);
    body += ')';
}
// Append the body of a table to 'body', linear in the number of keys. Keys that are the
// 'positional' 0, 1, ... are found by a test of each bit of the index of 'indexWidth' bits, which
// a solve splits on faster than on a test of each key, '(ite (= ?i k) v ...)', as other keys are.
static void appendTableBody(std::string& body, const std::vector<std::string>& keys,
                            const std::vector<std::string>& values, bool positional,
                            int indexWidth, const std::string& otherwise) {
    if (positional && !values.empty()) {
        // The positions fit the index, which the compiler makes at least 32 bits wide
        assert(indexWidth >= 64 || values.size() < (uint64_t{1} << indexWidth));
        int bits = 0;
        while ((size_t{1} << bits) < values.size()) ++bits;
        body += "(ite (bvult ?i (_ bv" + std::to_string(values.size()) + ' '
                + std::to_string(indexWidth) + ")) ";
        appendBitTests(body, values, 0, bits - 1);
        body += ' ' + otherwise + ')';
        return;
    }
    for (size_t j = 0; j < keys.size(); ++j) {
        body += "(ite (= ?i " + keys[j] + ") " + values[j] + ' ';
    }
    body += otherwise;
    body.append(keys.size(), ')');
}

std::string VlRandomizerState::table_end(const std::string& otherwise) {
    TableBuilder builder = std::move(m_tableBuilders.back());
    m_tableBuilders.pop_back();
    std::string body;
    appendTableBody(body, builder.keys, builder.values, builder.positional, builder.indexWidth,
                    otherwise);
    size_t hash = std::hash<std::string>{}(builder.head);
    hash = hash * 31 + std::hash<std::string>{}(body);
    m_pendingTablesHash
        ^= hash + 0x9e3779b9 + (m_pendingTablesHash << 6) + (m_pendingTablesHash >> 2);
    const auto range = m_tableIds.equal_range(hash);
    for (auto it = range.first; it != range.second; ++it) {
        if (m_tables[it->second] == body && m_tableHeads[it->second] == builder.head) {
            return m_tableNames[it->second];
        }
    }
    m_tableIds.emplace(hash, m_tables.size());
    m_tableNames.push_back("__Vt" + std::to_string(m_tables.size()) + m_tablePrefix);
    m_tables.push_back(std::move(body));
    m_tableHeads.push_back(std::move(builder.head));
    m_tableNeeds.push_back(builder.needs);
    return m_tableNames.back();
}

void VlRandomizerState::nested_into(VlRandomizerState& into, const std::string& path, bool keyed) {
    VlRandomizerState& rootr = into.m_nestedIntop ? *into.m_nestedIntop : into;
    m_tablePrefix = rootr.m_tablePrefix + '.' + std::to_string(rootr.m_tablesMerged++);
    m_nestedIntop = &rootr;
    if (!into.m_nestedKeyTop.empty()) {
        // Merged on the way from an object whose merges are keyed: by a key in reach order
        // under that object's path, so the names do not grow with the depth
        std::vector<std::string>& keys = rootr.m_nestedChains[into.m_nestedKeyTop];
        m_nestedPath = into.m_nestedKeyTop + ".__Vm" + std::to_string(keys.size());
        keys.push_back(m_nestedPath);
        m_nestedKeyTop = into.m_nestedKeyTop;
    } else {
        m_nestedPath = into.m_nestedIntop ? into.m_nestedPath + '.' + path : path;
        if (keyed) m_nestedKeyTop = m_nestedPath;
    }
    rootr.m_nestedSeen.emplace(this);
}

void VlRandomizerState::emitAsserts(std::ostream& os, const std::vector<std::string>& extras,
                                    bool named) const {
    int j = 0;
    for (const std::string& constraint : m_constraints) {
        if (named) {
            os << "(assert (! (= #b1 " << constraint << ") :named __Vcons" << j++ << "))\n";
        } else {
            os << "(assert (= #b1 " << constraint << "))\n";
        }
    }
    for (const std::string& extra : extras) {
        if (named) {
            os << "(assert (! (= #b1 " << extra << ") :named __Vcons" << j++ << "))\n";
        } else {
            os << "(assert (= #b1 " << extra << "))\n";
        }
    }
}

// Constant-array constructors are outside the restricted array/bit-vector logics.
static bool constraintsUseConstArray(const std::vector<std::string>& constraints) {
    for (const std::string& constraint : constraints) {
        if (constraint.find("(as const (Array ") != std::string::npos) return true;
    }
    return false;
}

bool VlRandomizerState::usesConstArrays() const {
    return constraintsUseConstArray(m_constraints) || constraintsUseConstArray(m_softConstraints)
           || constraintsUseConstArray(m_distPicks) || tablesNeed(TABLE_CONST_ARRAY);
}

void VlRandomizerState::emitSetLogic(std::ostream& os, const char* logicp, bool constArrays) {
    // Options come before the logic, which a (reset) took back
    if (constArrays && s_takesArraysExp) os << "(set-option :arrays-exp true)\n";
    os << "(set-logic " << logicp << ")\n";
}

bool VlRandomizerState::emitFlat(std::ostream& os, const std::vector<std::string>& uniqueExprs,
                                 bool randcExclusions) const {
    emitSetLogic(os, solverLogic(), usesConstArrays());
    emitDefines(os);
    emitDeclares(os, m_checkOnly);
    emitAsserts(os, uniqueExprs, false);
    // randc exclusions vs. a pinned current value would make every check
    // trivially UNSAT after the first cycle.
    return randcExclusions && !m_checkOnly && emitRandcExclusions(os);
}

void VlRandomizerState::emitExtraAsserts(std::ostream& os,
                                         const std::vector<std::string>& extras) const {
    for (const std::string& extra : extras) os << "(assert (= #b1 " << extra << "))\n";
}

bool VlRandomizerState::persists(VlSolverSession& sess) const VL_REQUIRES(sess.m_mutex) {
    return spreads() && !m_checkOnly && !m_freshBuild && sess.persistOk();
}

void VlRandomizerState::level0Rebuilt(VlSolverSession& sess, const std::function<void()>& rebuild)
    VL_REQUIRES(sess.m_mutex) {
    // Not over a persistent base, whose solve's scope is pushed over it
    sess.reset();
    VL_RESTORER(m_freshBuild);
    m_freshBuild = true;
    rebuild();
}

void VlRandomizerState::emitOverBase(VlSolverSession& sess, const char* logicp,
                                     bool constArrays) const VL_REQUIRES(sess.m_mutex) {
    std::ostringstream head;
    emitSetLogic(head, logicp, constArrays);
    emitDefines(head);
    emitDeclares(head, false);
    std::vector<std::string> asserts;
    asserts.reserve(m_constraints.size());
    for (const std::string& constraint : m_constraints) {
        asserts.push_back("(assert (= #b1 " + constraint + "))\n");
    }
    const std::unordered_set<std::string> mine{asserts.begin(), asserts.end()};
    // A transaction with a check cut short dropped the base at its end (see end())
    const bool sameHead = head.str() == sess.m_baseHead && sess.m_baseSolves < persistBaseSolves;
    size_t shared = 0;  // Of the base's constraints, those of this solve
    for (const std::string& kept : sess.m_base) shared += mine.count(kept);
    std::iostream& os = sess.os();
    if (!sameHead || shared != sess.m_base.size()) {
        // Keep the constraints shared with the solves before when they are most of this
        // solve's: the others are likely those that change from call to call
        const bool keepShared = sameHead && 2 * shared > asserts.size();
        std::vector<std::string> base;
        std::unordered_set<std::string> baseSet;
        for (const std::string& text : asserts) {
            if ((!keepShared || sess.m_baseSet.count(text)) && baseSet.insert(text).second) {
                base.push_back(text);
            }
        }
        sess.reset();
        emitSessionOptions(os, true);
        os << head.str();
        for (const std::string& text : base) os << text;
        sess.m_baseHead = head.str();
        sess.m_base.swap(base);
        sess.m_baseSet.swap(baseSet);
        sess.m_baseSolves = 0;
        sess.m_depth = 0;
    }
    ++sess.m_baseSolves;
    m_persisted = true;
    sess.push();
    for (const std::string& text : asserts) {
        if (!sess.m_baseSet.count(text)) os << text;
    }
}

void VlRandomizerState::checkPersisted(VlSolverSession& sess,
                                       const std::vector<std::string>& uniqueExprs)
    VL_REQUIRES(sess.m_mutex) {
    std::iostream* const osp = sess.m_persistCheck ? sess.sideSolver() : nullptr;
    if (!osp) return;
    std::iostream& os = *osp;
    os << "(reset)\n";
    // Of values written, so limited as the checks after them; one cut short tells nothing
    if (sess.takesLimit()) VlSolverSession::emitLimit(os, boundedLimit());
    emitSetLogic(os, solverLogic(), usesConstArrays());
    emitDefines(os);
    emitDeclares(os, false);
    // Each variable the solve wrote pinned to its value; a disabled one keeps its value, as it
    // is not written, and is as free as in the solve
    for (const auto& var : m_vars) {
        if (isDisabledName(var.first)) continue;
        const int elements = var.second->dimension() ? var.second->elementCount() : 1;
        for (int j = 0; j < elements; ++j) {
            os << "(assert (=";
            var.second->emitElement(os, j);
            os << ' ';
            var.second->emitConcreteValue(os, j);
            os << "))\n";
        }
    }
    emitAsserts(os, uniqueExprs, false);
    os << "(check-sat)\n";
    // Not a failed check, which a broken solver gives
    if (sess.sideStatus() == VlSolverStatus::UNSAT) {
        VL_WARN_MT(__FILE__, __LINE__, "randomize",
                   "Internal: +verilator+solver+persist+check: a solve over the persistent base "
                   "gave values its constraints do not allow");
    }
}

void VlRandomizerState::emitFresh(VlSolverSession& sess,
                                  const std::vector<std::string>& uniqueExprs)
    VL_REQUIRES(sess.m_mutex) {
    std::iostream& os = sess.os();
    if (persists(sess)) {
        sess.restart();
        emitOverBase(sess, solverLogic(), usesConstArrays());
        emitExtraAsserts(os, uniqueExprs);
        if (!m_checkOnly) emitRandcExclusions(os);
    } else {
        sess.reset();
        emitSessionOptions(os, true);
        emitFlat(os, uniqueExprs);
    }
    // The sums prePinSums drew, which the values written hold
    for (const std::string& pin : m_prePinAsserts) os << "(assert " << pin << ")\n";
}

std::vector<std::string> VlRandomizerState::keptTerms() const {
    std::vector<std::string> terms;
    const auto kept = [&](uint32_t id) { return id < m_softKept.size() && m_softKept[id]; };
    for (size_t i = 0; i < m_softConstraints.size(); ++i) {
        if (kept(m_softIds[i])) terms.push_back(m_softConstraints[i]);
    }
    // The values a solve of sizes kept that the relaxation kept
    for (size_t i = 0; i < m_keptLayerPins.size() && i < m_keptLayerPinKept.size(); ++i) {
        if (m_keptLayerPinKept[i]) terms.push_back(m_keptLayerPins[i]);
    }
    for (size_t i = 0; i < m_distPicks.size(); ++i) {
        if (kept(m_distPickIds[i])) terms.push_back(m_distPicks[i]);
    }
    return terms;
}

void VlRandomizerState::emitKept(std::ostream& os) const {
    for (const std::string& term : keptTerms()) os << "(assert (= #b1 " << term << "))\n";
}

void VlRandomizerState::emitRetained(VlSolverSession& sess,
                                     const std::vector<std::string>& uniqueExprs)
    VL_REQUIRES(sess.m_mutex) {
    std::iostream& os = sess.os();
    emitFresh(sess, uniqueExprs);
    sess.limitChecks(sess.limit());  // Which the (reset) need not keep
    emitKept(os);
}

bool VlRandomizerState::nextFlat(VlRNG& rngr, VlSolverSession& sess,
                                 const std::vector<std::string>& uniqueExprs)
    VL_REQUIRES(sess.m_mutex) {
    // A weighted draw is taken in the session the solve leaves, not of UniGen2's samples
    if (spreads() && m_randcVarNames.empty() && !m_checkOnly && !hasFrozenVar() && !distDraws()) {
        // Whether an earlier round of the call broke the solver
        const bool broke = sess.broke();
        if (unigen2(rngr, sess, uniqueExprs)) return true;
        // Sampling that broke the solver is a spread that broke it
        if (!broke && sess.broke()) m_spreadFailed = true;
    }
    VlSolverTxn txn{sess};
    if (!txn.ok()) return false;
    std::iostream& os = sess.os();
    m_randcSuppressed.clear();
    std::vector<std::string> bounded;  // uniqueExprs and the sizes kept, if any
    // Solved again, with the exhausted randc cycles restarted, if unsatisfiable with exclusions
    // What unlimitedSession builds the session again with, the attempt's build given it
    RelaxLift lift;
    for (int attempt = 0; attempt < 2; ++attempt) {
        // The sums drawn first, by this attempt only: an attempt after a retry of the sizes
        // draws them again (see prePinSums)
        m_prePinned.clear();
        m_prePinnedTerms.clear();
        m_prePinAsserts.clear();
        const FreeElements free = freeElements();
        bool excluded = false;  // Randc exclusions were asserted
        // The seed, drawn once, as the base may be built again (see relaxRebuilt)
        std::ostringstream seed;
        // Check-only results are not random, so leave the random state alone
        if (!persists(sess) && !spreads() && !m_checkOnly) emitSolverSeed(seed, rngr);
        const auto emitBase = [&]() VL_REQUIRES(sess.m_mutex) {
            if (persists(sess)) {
                emitOverBase(sess, solverLogic(), usesConstArrays());
                emitExtraAsserts(os, uniqueExprs);
                excluded = emitRandcExclusions(os);
            } else {
                sess.leaveBase();
                // Lets the diversity pins, or checkFree, learn which assumptions conflict
                emitSessionOptions(os, spreads() || !free.empty());
                os << seed.str();
                excluded = emitFlat(os, uniqueExprs);
            }
        };
        emitBase();
        // Randc exclusions apply only to a randc a constraint names
        const bool hasHard = !m_constraints.empty() || !uniqueExprs.empty();
        lift = RelaxLift{};
        if (relaxSoftConstraints(sess, emitBase, hasHard, true, lift) != VlSolverStatus::SAT) {
            return false;
        }
        if (!boundSizes(sess, uniqueExprs, bounded, lift, emitBase)) return false;
        // The sums drawn before, and held, asserted: unless elements are free, the check is of
        // the same assumptions as the one that held them, which the solver answers at once
        // The check of those sums, asserted, satisfied, with no member free, is the solve's: its
        // model, read by prePinSums
        bool prePinHeld = free.empty();
        const size_t prePins = !m_checkOnly && !attempt && (spreads() || distDraws())
                                   ? prePinSums(rngr, sess, lift, emitBase, prePinHeld)
                                   : 0;
        const bool prePinModel = prePins && prePinHeld;
        VlSolverStatus status;
        // The relaxation's check of the hard constraints alone, without a limit, of which no
        // soft was kept after, held its model: the solution, unless sizes or sums drawn first
        // were asserted since, or members are free; the session is built again for the checks
        // that follow, all limited
        bool solved
            = lift.solved && free.empty() && !prePins && (!m_keepSizes || m_sizeStarts.empty());
        lift.solved = false;
        if (solved) {
            // A reply of a form not read whole is not, and the check is made instead
            std::istringstream is{lift.held.reply};
            bool fallback = false;
            if (!parseModel(is, lift.held.requested,
                            lift.held.whole.empty() ? nullptr : &lift.held.whole, &fallback)
                && !fallback) {
                return false;
            }
            solved = !fallback;
            lift.held = HeldModel{};
        }
        if (solved) {
            unlimitedSession(sess, lift);
            ++m_modelWrites;
            status = VlSolverStatus::SAT;
        } else if (prePins && free.empty()) {
            // Its model, if not read, still held
            status = VlSolverStatus::SAT;
        } else {
            status = checkFree(rngr, sess, free, lift, emitBase);
        }

        if (status != VlSolverStatus::SAT) {
            if (status != VlSolverStatus::UNSAT) return false;
            // Built again from nothing, without the base, to find the exhausted cycles
            sess.reset();
            if (excluded && !attempt) {
                emitSessionOptions(os, true);
                emitFlat(os, uniqueExprs, false);
                if (!restartExhaustedRandc(sess)) return false;
                continue;
            }
            // Skip the unsat-core path in check-only: it re-declares vars
            // without pinning, so the solver's free assignment would clobber
            // user state.
            if (m_checkOnly) return false;
            // Genuine unsat: report via unsat-core, unless the call tries other sizes
            m_unsat = true;
            if (!m_quietUnsat) reportUnsatSetup(sess, uniqueExprs);
            return false;
        }
        if (!solved && !prePinModel && !applyModel(sess)) return false;

        if (!m_checkOnly) {
            const VlSolverOptional optional{sess};
            const bool draws = distDraws();
            // The draws' limit; the spreading sets its own
            const VlSolverLimit bound{sess, draws ? boundedLimit() : 0};
            sess.holdReplies(true);
            // The constraints asserted again by a solve after a reset, and the dist draws
            std::vector<std::string> asserted;
            m_distValues.clear();
            // The values written stand if the draws fail, or are cut short. Those of the draws
            // are left for the spreading, and written if it writes none.
            if (draws) asserted = bounded.empty() ? uniqueExprs : bounded;
            bool deferred = false;
            const VlSolverStatus drawn
                = draws ? solveDist(rngr, sess, asserted, deferred) : VlSolverStatus::SAT;
            // Cut short, the values written stand, as solveDist warned
            const bool cut = drawn == VlSolverStatus::UNKNOWN && sess.limited();
            if (!cut && drawn != VlSolverStatus::SAT) {
                m_spreadFailed = true;
            } else if (!cut && spreads()) {
                const bool written = solveDiversity(rngr, sess, nullptr,
                                                    draws             ? &asserted
                                                    : bounded.empty() ? &uniqueExprs
                                                                      : &bounded);
                if (deferred && !written) distWritten(sess, asserted);
                m_spreadFailed |= sess.failed();
            }
            sess.holdReplies(false);
            // Check-only must not advance randc cycle state.
            recordRandcValues();
        }
        return true;
    }
    return false;  // Should not reach here
}

// The limit of a check spreading nterms terms: checks spreading more terms take more work,
// about the square of their number
static uint64_t spreadCheckLimit(uint64_t nterms) {
    return std::min(diversityCheckLimitMax,
                    diversityCheckLimit + diversityCheckLimitSquare * nterms * nterms);
}
// The limit of the solve again in a fresh session after spreading nterms gives up
static uint64_t freshLimit(uint64_t nterms) {
    return std::min(diversityCheckLimitMax, diversityFreshLimit * spreadCheckLimit(nterms));
}

// The limit of a check the call can do without, once it wrote a solution: as the solve again
// in a fresh session after spreading gives up is, diversityFreshLimit times the limit of a
// check spreading the call's variables and array elements
uint64_t VlRandomizerState::boundedLimit() const {
    uint64_t nterms = 0;
    forEachSolved([&](const VlRandomVar&, uint64_t elements) { nterms += elements; });
    return freshLimit(std::min<uint64_t>(nterms, diversityMaxTerms));
}

// The bits of the variables and the elements of the arrays to solve
uint64_t VlRandomizerState::solverBits() const {
    uint64_t bits = 0;
    forEachSolved(
        [&](const VlRandomVar& var, uint64_t elements) { bits += elements * var.width(); });
    return bits;
}

// Enumerate one cell of the solution space, and cache the solutions in m_ug2.loThreshWitnesses.
// The next call with the same constraint set will drain the cache before running the full
// mechanism again.
bool VlRandomizerState::unigen2(VlRNG& rngr, VlSolverSession& sess,
                                const std::vector<std::string>& uniqueExprs)
    VL_REQUIRES(sess.m_mutex) {
    // A size kept is kept by the flat solve: cached witnesses would hold earlier sizes
    if (!m_softConstraints.empty() || !m_distPicks.empty() || m_keepSizes) return false;
    // Its XORs span every bit, which gets slow to solve (about a minute per call at 16k
    // bits) while the large-space cells it can afford are poorly spread, so wide problems
    // use the flat path
    if (solverBits() > ug2MaxBits) return false;

    const size_t currentHash = hashConstraints(uniqueExprs);
    // The set in full, made only where the hash matches, as two sets can have one hash: the
    // samples of one would then be drawn for the other, violating its constraints
    std::string currentKey;
    bool keyMade = false;
    const auto sameSet = [&](const Unigen2State& state) {
        if (state.paramHash != currentHash) return false;
        if (!keyMade) {
            currentKey = constraintsKey(uniqueExprs);
            keyMade = true;
        }
        return state.paramKey == currentKey;
    };
    // Of the constraints of the randomizer this one is a copy of, as of the same seed, its
    // samples are drawn, swapped in for the draw, so another call draws the next (see
    // shareSamples)
    Unigen2State* const sharedp
        = m_ug2Sharedp && m_ug2Sharedp->rngReseeds == m_ug2.rngReseeds && sameSet(*m_ug2Sharedp)
              ? m_ug2Sharedp
              : nullptr;
    struct SharedSwap final {
        Unigen2State& m_own;  // This randomizer's state, holding the shared one meanwhile
        Unigen2State* const m_sharedp;  // The shared state swapped in, nullptr if none
        ~SharedSwap() {
            if (m_sharedp) std::swap(m_own, *m_sharedp);
        }
    } const sharedSwap{m_ug2, sharedp};
    if (sharedp) std::swap(m_ug2, *sharedp);
    // Params and batch are computed for specific constraint set, so drop them
    // once it changes.
    if (!sameSet(m_ug2)) {
        m_ug2.loThreshWitnesses.clear();
        m_ug2.paramsValid = false;
        m_ug2.isLargeSpace = false;
        m_ug2.abv = false;
        m_ug2.paramHash = currentHash;
        if (!keyMade) currentKey = constraintsKey(uniqueExprs);
        m_ug2.paramKey = std::move(currentKey);
        // First sighting of this constraint set.
        // Decline now and let the next call with the same set run UG2.
        return false;
    }
    // With no element to enumerate there is nothing to sample, and bsat() would send an empty
    // (get-value ()); the plain solve still checks the constraints. Asks this call's array table,
    // as the variables' own array info and counts may still describe an earlier call.
    if (std::none_of(m_vars.begin(), m_vars.end(), [this](const auto& var) {
            return var.second->dimension() == 0
                   || var.second->hasMatchingElements(m_arr_vars, var.second->name());
        })) {
        return false;
    }

    // Nothing cached from a previous UG2 run, so refill the batch first.
    if (m_ug2.loThreshWitnesses.empty()) {
        VlSolverTxn txn{sess};
        if (!txn.ok()) return false;
        std::iostream& solver = sess.os();

        // QF_BV enumerates most cells fastest, but the parity constraints over a sum of many wide
        // terms make some of its checks take minutes, which z3's SMT core, with QF_ABV, answers
        // in a moment. So with z3 each check of an enumeration with QF_BV is made under a bound
        // of work, not of time; one check past it has the enumeration made again with QF_ABV,
        // from the same random state, and the object's next ones with QF_ABV too until its
        // constraints change or it is seeded again. The choice is the object's own: its values
        // depend on its random state and constraints, not on other objects. Another solver
        // keeps QF_BV.
        const char* logicp = m_ug2.abv ? "QF_ABV" : solverLogic();
        bool limited = !std::strcmp(logicp, "QF_BV") && sess.m_isZ3 && !persists(sess);
        // Before an enumeration under the bound, to take back
        const VlRNG rngBefore = rngr;
        std::unique_ptr<Unigen2State> ug2Beforep;
        if (limited) ug2Beforep.reset(new Unigen2State{m_ug2});
        while (true) {
            sess.leaveBase();
            emitSessionOptions(solver, false);
            emitSetLogic(solver, logicp, usesConstArrays());
            emitDefines(solver);
            emitDeclares(solver, false);
            emitAsserts(solver, uniqueExprs, false);
            const uint64_t limitHits = sess.limitHits();
            if (limited) sess.limitChecks(samplerBvLimit);
            // Searches once per constraint set for how finely to cut the space, and caches
            // parameters
            bool sampled = m_ug2.paramsValid || estimateParameters(sess, rngr);
            if (sampled && !m_ug2.paramsValid) {
                m_ug2.paramsValid = true;
                m_ug2.lastSuccessI = -1;  // new params, so the old hint no longer applies
            }
            sampled = sampled && generateSamples(sess, rngr);
            if (limited) {
                sess.limitChecks(0);
                limited = false;
                if (sess.limitHits() != limitHits) {
                    solver << "; sampler logic QF_ABV\n";
                    sess.reset();
                    logicp = "QF_ABV";
                    rngr = rngBefore;
                    m_ug2 = *ug2Beforep;
                    m_ug2.abv = true;
                    continue;
                }
            }
            // A failed enumeration, as after a solver error, falls back to the plain solve
            if (!sampled) return false;
            break;
        }
    }

    // Cached or just refilled - there is a witness to write into the variables
    Witness witness = std::move(m_ug2.loThreshWitnesses.back());
    m_ug2.loThreshWitnesses.pop_back();
    writeBackWitness(witness);
    // A large space's cells are too large to enumerate, so its samples are the solver's choice
    // in one cell, not a uniform draw (IEEE 1800-2023 18.5.9): neighbours of a solution of
    // values mostly zero, which takes the branches of a chain of guards far from their shares
    // of the solutions, and the bits of a wide variable its constraints leave free far from
    // random. The values of the variables no constraint couples to another are moved toward a
    // uniform draw, and the chains' variables are spread again, which draws each chain by
    // those shares, the others kept.
    if (m_ug2.isLargeSpace) {
        moveAlone(rngr, sess, uniqueExprs, witness);
        if (!m_spreadGuards.empty() || !m_rowGuards.empty()) {
            respreadChains(rngr, sess, uniqueExprs, witness);
        }
    }
    return true;
}

// The variables of the chains of guards (see spread_guard, spread_row_guard): their selectors
// and targets. A chain is described only while no constraint couples its variables to another
// (see SpreadCoupling), so they are a part of the space independent of the rest.
std::set<std::string> VlRandomizerState::chainVarNames() const {
    std::unordered_set<const void*> chainps;
    for (const FastConstraint& guard : m_spreadGuards) chainps.insert(guard.datap);
    for (const FastConstraint& target : m_spreadConstraints) {
        if (target.guard != -1) chainps.insert(target.datap);
    }
    for (const FastConstraint& guard : m_rowGuards) chainps.insert(guard.base);
    for (const FastConstraint& target : m_rowTargets) chainps.insert(target.base);
    std::set<std::string> names;
    for (const auto& var : m_vars) {
        if (chainps.count(var.second->VlRandomVar::datap(0))) names.insert(var.first);
    }
    return names;
}

// The variables no constraint names with another, nor of a size or a uniqueness group: each a
// part of the space of its own, whatever the values of the others. A constraint names the
// variables of a class handle or of an array by their root, which is what is compared.
std::set<std::string> VlRandomizerState::aloneVarNames() const {
    const auto rootOf = [](const std::string& name) { return name.substr(0, name.find('.')); };
    std::unordered_set<std::string> coupled;  // Roots
    size_t begin = 0;
    for (const size_t end : m_constraintVarEnds) {
        const std::string first = begin < end ? rootOf(m_constraintVarNames[begin]) : "";
        bool several = false;
        for (size_t i = begin + 1; i < end; ++i) {
            several |= rootOf(m_constraintVarNames[i]) != first;
        }
        if (several) {
            for (size_t i = begin; i < end; ++i) coupled.insert(rootOf(m_constraintVarNames[i]));
        }
        begin = end;
    }
    for (const auto& group : m_uniqueArrays) {
        for (const std::string& name : group.second) coupled.insert(rootOf(name));
    }
    std::set<std::string> names;
    for (const auto& var : m_vars) {
        if (!coupled.count(rootOf(var.first)) && !m_sizeVars.count(var.first)) {
            names.insert(var.first);
        }
    }
    return names;
}

// Of the literal lit of a value width bits wide, as the solver writes it, #b or #x, its bits,
// the most significant first; false if of another notation or width
static bool smtLiteralBits(const std::string& lit, int width, std::string& bitsr) {
    bitsr.clear();
    if (lit.size() == static_cast<size_t>(width) + 2 && !lit.compare(0, 2, "#b")) {
        bitsr = lit.substr(2);
        return bitsr.find_first_not_of("01") == std::string::npos;
    }
    if (width % 4 || lit.size() != static_cast<size_t>(width / 4) + 2 || lit.compare(0, 2, "#x")) {
        return false;
    }
    for (size_t i = 2; i < lit.size(); ++i) {
        const char c = static_cast<char>(std::tolower(static_cast<unsigned char>(lit[i])));
        const int digit = std::isdigit(static_cast<unsigned char>(c)) ? c - '0'
                          : c >= 'a' && c <= 'f'                      ? c - 'a' + 10
                                                                      : -1;
        if (digit < 0) return false;
        for (int b = 3; b >= 0; --b) bitsr += (digit >> b) & 1 ? '1' : '0';
    }
    return true;
}

// Move the values of the variables alone (see aloneVarNames), but those of the chains of
// guards, from witness toward a uniform draw of the solutions (IEEE 1800-2023 18.5.9), by
// moves of blocks of the bits of their elements: a block is given a random value, every other
// bit and variable kept, and keeps it if the constraints hold. Each move keeps a uniform draw
// uniform, as the value proposed is of the same chance whatever the block's, so the moves
// leave the sample no farther from a uniform draw than witness, whatever the constraints. The
// blocks are fixed before any move, so which are tried does not depend on the values: each
// element, then the halves of each block of the last level, in a random order of the elements,
// down to ug2MoveMinBits, within ug2MoveChecks checks. witness takes the values moved.
void VlRandomizerState::moveAlone(VlRNG& rngr, VlSolverSession& sess,
                                  const std::vector<std::string>& uniqueExprs, Witness& witness)
    VL_REQUIRES(sess.m_mutex) {
    std::set<std::string> names = aloneVarNames();
    for (const std::string& name : chainVarNames()) names.erase(name);
    struct MoveElem final {
        const std::string* namep;  // Of the variable
        int index;  // Of the element
        std::string bits;  // Its value, the most significant bit first
        int lit;  // Number of the assumption of its value, -1 until declared
    };
    std::vector<MoveElem> elems;
    std::vector<std::pair<const std::string*, int>> keptElems;  // Of those, of no known value
    for (const std::string& name : names) {
        const auto it = witness.find(name);
        if (it == witness.end()) continue;
        const int width = m_vars.at(name)->width();
        for (const auto& elem : it->second) {
            std::string bits;
            if (smtLiteralBits(elem.second, width, bits)) {
                elems.push_back({&it->first, elem.first, std::move(bits), -1});
            } else {
                keptElems.emplace_back(&it->first, elem.first);
            }
        }
    }
    if (elems.empty()) return;
    // The blocks, of an element, its bits msb to lsb, as numbered from the least significant
    struct MoveBlock final {
        size_t elem;
        int msb;
        int lsb;
    };
    std::vector<MoveBlock> blocks;
    std::vector<MoveBlock> level;
    for (size_t e = 0; e < elems.size(); ++e) {
        level.push_back({e, static_cast<int>(elems[e].bits.size()) - 1, 0});
    }
    for (size_t i = level.size(); i > 1; --i) {
        std::swap(level[i - 1], level[VL_RANDOM_RNG_I(rngr) % i]);
    }
    while (!level.empty() && blocks.size() < ug2MoveChecks) {
        const size_t take = std::min(level.size(), ug2MoveChecks - blocks.size());
        blocks.insert(blocks.end(), level.begin(), level.begin() + take);
        std::vector<MoveBlock> halves;
        for (const MoveBlock& block : level) {
            const int width = block.msb - block.lsb + 1;
            if (width < 2 * ug2MoveMinBits) continue;
            const int mid = block.lsb + width / 2;
            halves.push_back({block.elem, block.msb, mid});
            halves.push_back({block.elem, mid - 1, block.lsb});
        }
        level.swap(halves);
    }
    VlSolverTxn txn{sess};
    if (!txn.ok()) return;
    std::iostream& os = sess.os();
    sess.leaveBase();
    // Limited in this transaction too, as a solver may lose the limit with a (reset)
    const VlSolverOptional optional{sess};
    const VlSolverLimit limited{sess, boundedLimit()};
    emitFlat(os, uniqueExprs);
    // Every other variable is kept at the witness
    for (const auto& var : witness) {
        if (names.count(var.first)) continue;
        for (const auto& elem : var.second) {
            os << "(assert (= ";
            m_vars.at(var.first)->emitElement(os, elem.first);
            os << ' ' << elem.second << "))\n";
        }
    }
    for (const auto& kept : keptElems) {
        os << "(assert (= ";
        m_vars.at(*kept.first)->emitElement(os, kept.second);
        os << ' ' << witness.at(*kept.first).at(kept.second) << "))\n";
    }
    int lits = 0;
    // The literal of value bits of element elem, numbered num
    const auto declareLit = [&](const MoveElem& elem, const std::string& bits, int num) {
        os << "(declare-fun __Vm" << num << " () Bool)\n";
        os << "(assert (= __Vm" << num << " (= ";
        m_vars.at(*elem.namep)->emitElement(os, elem.index);
        os << " #b" << bits << ")))\n";
    };
    std::vector<bool> moved(elems.size(), false);
    for (const MoveBlock& block : blocks) {
        MoveElem& elem = elems[block.elem];
        std::string bits = elem.bits;
        const int width = static_cast<int>(bits.size());
        IData random = 0;
        for (int b = block.lsb; b <= block.msb; ++b) {
            if (!((b - block.lsb) & VL_SIZEBITS_I)) random = VL_RANDOM_RNG_I(rngr);
            bits[width - 1 - b]
                = VL_BITISSET_I(random, (b - block.lsb) & VL_SIZEBITS_I) ? '1' : '0';
        }
        for (MoveElem& other : elems) {
            if (other.lit < 0 && &other != &elem) {
                other.lit = lits++;
                declareLit(other, other.bits, other.lit);
            }
        }
        const int moveLit = lits++;
        declareLit(elem, bits, moveLit);
        os << "(check-sat-assuming (";
        for (const MoveElem& other : elems) {
            if (&other != &elem) os << " __Vm" << other.lit;
        }
        os << " __Vm" << moveLit << "))\n";
        const VlSolverStatus status = sess.readStatus();
        if (status == VlSolverStatus::SAT) {
            elem.bits = std::move(bits);
            elem.lit = moveLit;
            moved[block.elem] = true;
        } else if (status != VlSolverStatus::UNSAT) {
            // Not answered, as by a solver without assumptions: the values moved so far stand
            if (status == VlSolverStatus::FAIL) sess.resync();
            break;
        }
    }
    Witness changed;
    for (size_t e = 0; e < elems.size(); ++e) {
        if (!moved[e]) continue;
        const std::string value = "#b" + elems[e].bits;
        witness[*elems[e].namep][elems[e].index] = value;
        changed[*elems[e].namep][elems[e].index] = value;
    }
    writeBackWitness(changed);
}

// Spread again the variables of the chains of guards (see chainVarNames), the others kept at the
// values of witness, which they take
void VlRandomizerState::respreadChains(VlRNG& rngr, VlSolverSession& sess,
                                       const std::vector<std::string>& uniqueExprs,
                                       const Witness& witness) VL_REQUIRES(sess.m_mutex) {
    const std::set<std::string> chainNames = chainVarNames();
    std::set<std::string> kept;
    for (const auto& var : m_vars) {
        if (!chainNames.count(var.first)) kept.insert(var.first);
    }
    VlSolverTxn txn{sess};
    if (!txn.ok()) return;
    std::iostream& os = sess.os();
    sess.leaveBase();
    // Limited in this transaction too, as a solver may lose the limit with a (reset)
    const VlSolverOptional optional{sess};
    const VlSolverLimit limited{sess, boundedLimit()};
    emitSessionOptions(os, true);
    emitFlat(os, uniqueExprs);
    for (const std::string& name : kept) {
        const auto it = witness.find(name);
        if (it == witness.end()) continue;
        for (const auto& elem : it->second) {
            os << "(assert (= ";
            m_vars.at(name)->emitElement(os, elem.first);
            os << ' ' << elem.second << "))\n";
        }
    }
    os << "(check-sat)\n";
    // The witness stands if the spreading cannot start, as it does if the spreading fails, and
    // if the check is cut short
    const VlSolverStatus status = sess.readStatus();
    if (status == VlSolverStatus::UNKNOWN && sess.limited()) return;
    if (status != VlSolverStatus::SAT || !applyModel(sess)) {
        m_spreadFailed = true;
        return;
    }
    sess.holdReplies(true);
    solveDiversity(rngr, sess, &kept, &uniqueExprs);
    m_spreadFailed |= sess.failed();
    sess.holdReplies(false);
}

void VlRandomizerState::writeBackWitness(const Witness& witness) {
    // One copy of the elements registered, which all the arrays read
    std::shared_ptr<const ArrayInfoMap> arrVarsp;
    for (const auto& varEntry : witness) {
        if (m_sizeSolve && !m_sizeVars.count(varEntry.first)) continue;
        const auto& varp = m_vars.at(varEntry.first);
        keepRoundValues(*varp);
        for (const auto& elemEntry : varEntry.second) {
            if (varp->dimension() > 0) {
                // set() needs current array info, and a witness from the
                // cached batch skips the solver, so nothing else sets it.
                if (!arrVarsp) arrVarsp = std::make_shared<const ArrayInfoMap>(m_arr_vars);
                varp->setArrayInfo(arrVarsp);
                std::ostringstream idxStream;
                idxStream << "#x" << std::hex << std::setw(8) << std::setfill('0')
                          << elemEntry.first;
                setSolved(*varp, idxStream.str(), elemEntry.second);
            } else {
                setSolved(*varp, "", elemEntry.second);
            }
        }
    }
}

// Ask for a solution, block it, ask again - so every answer is a new one.
int VlRandomizerState::bsat(VlSolverSession& sess, size_t bound, std::vector<Witness>& witnesses,
                            VlRNG* diversifyRngp) VL_REQUIRES(sess.m_mutex) {
    std::iostream& solver = sess.os();
    witnesses.clear();
    witnesses.reserve(bound);
    // get-value responses preserve request order, so build the (var,
    // element) order once and read results back positionally.
    std::vector<std::pair<std::string, int>>& order = m_ug2.bsatOrder;
    order.clear();
    for (const auto& var : m_vars) {
        const int elementCount = var.second->elementCount();
        for (int j = 0; j < elementCount; ++j) order.emplace_back(var.first, j);
    }

    int assumeNum = 0;
    while (witnesses.size() < bound) {
        VlSolverStatus status = VlSolverStatus::FAIL;
        if (diversifyRngp && !witnesses.empty()) {
            // To increase the randomization, add an assumption for one var in one specific call
            const Witness& prev = witnesses.back();
            const std::pair<std::string, int>& pick
                = order[VL_RANDOM_RNG_I(*diversifyRngp) % order.size()];
            solver << "(declare-fun __Vd" << assumeNum << " () Bool)\n";
            solver << "(assert (= __Vd" << assumeNum << " (not (=";
            m_vars.at(pick.first)->emitElement(solver, pick.second);
            solver << ' ' << prev.at(pick.first).at(pick.second) << "))))\n";
            solver << "(check-sat-assuming (__Vd" << assumeNum << "))\n";
            ++assumeNum;
            status = sess.readStatus();
            // The solver may not support assumptions; get back in step for the plain check
            if (status == VlSolverStatus::FAIL) sess.resync();
        }
        // After a check cut short by a resource limit, the solver may answer unknown to every
        // later check until a (reset), so the enumeration gives up (see unigen2)
        if (status != VlSolverStatus::SAT && !sess.cut()) {
            solver << "(check-sat)\n";
            status = sess.readStatus();
        }
        if (status != VlSolverStatus::SAT) {
            // "unsat" is the cell running out; anything else is the solver giving up
            if (VL_UNLIKELY(status != VlSolverStatus::UNSAT)) return -1;
            break;
        }

        solver << "(get-value (";
        for (const auto& entry : order) m_vars.at(entry.first)->emitElement(solver, entry.second);
        solver << "))\n";

        // Read the whole balanced reply first, so a malformed one cannot desync the pipe
        std::string reply;
        if (VL_UNLIKELY(!sess.readSExpr(reply))) return -1;
        std::istringstream is{reply};
        char c = 0;
        is >> c;  // readSExpr only returns a reply that opens with '('
        Witness witness;
        for (const auto& entry : order) {
            if (VL_UNLIKELY(!(is >> c) || c != '(')) return -1;  // LCOV_EXCL_BR_LINE
            // The var's name, or an element's (select ...): positional, so not its indices
            std::vector<std::string> indices;
            if (VL_UNLIKELY(termVarName(readSMTTerm(is), indices) != entry.first)) return -1;
            std::string value = readSMTLastTerm(is);
            const int width = m_vars.at(entry.first)->width();
            smtIndexedToBinary(value, width);
            // The batch outlives this call, so reject a bad value before it is cached
            if (VL_UNLIKELY(!validSMTNum(value) || !smtValueOfWidth(value, width))) return -1;
            witness[entry.first][entry.second] = value;
        }  // LCOV_EXCL_BR_LINE
        if (VL_UNLIKELY(!(is >> c) || c != ')')) return -1;  // LCOV_EXCL_BR_LINE

        // Forbid this exact assignment so the next
        // (check-sat) is forced to find a genuinely different witness.
        // SMT-LIB 'and' takes at least two operands, so a lone equality stands alone
        const bool single = order.size() == 1;
        solver << (single ? "(assert (not" : "(assert (not (and");
        for (const auto& varEntry : witness) {
            for (const auto& elemEntry : varEntry.second) {
                solver << " (=";
                m_vars.at(varEntry.first)->emitElement(solver, elemEntry.first);
                solver << ' ' << elemEntry.second << ")";
            }
        }
        solver << (single ? "))\n" : ")))\n");
        witnesses.push_back(std::move(witness));
    }  // LCOV_EXCL_BR_LINE
    return static_cast<int>(witnesses.size());
}

// Each equation selects a random subset of bits by a coin-flip for each bit, and then sets the XOR
// of those bits to a random value.
void VlRandomizerState::unigenXors(std::iostream& solver, VlRNG& rngr, int bits) {
    if (bits <= 0) return;  // 0 hash constraints == no extra assertion needed at all
    std::vector<bool> target(bits);
    for (int k = 0; k < bits; ++k) target[k] = VL_RANDOM_RNG_I(rngr) & 1;

    solver << "(assert ";
    solver << "(= #b";
    for (int k = 0; k < bits; ++k) solver << (target[k] ? '1' : '0');
    if (bits > 1) solver << " (concat";
    for (int k = 0; k < bits; ++k) {
        // Two #b0 seed the bvxor chain, so it has at least two operands (SMT-LIB 2.6)
        // even when this equation's coin flips select no bit; zeros cannot change an xor.
        solver << " (bvxor #b0 #b0";
        for (const auto& var : m_vars) {
            for (int j = 0; j < var.second->totalWidth(); ++j) {
                if (VL_RANDOM_RNG_I(rngr) & 1) var.second->emitExtract(solver, j);
            }
        }
        solver << ')';
    }
    if (bits > 1) solver << ')';
    solver << "))\n";
}

// --- UniGen2 constants ---
static constexpr double ug2Kappa = 0.638;  // Parameter controlling the tolerance of the uniformity
                                           // guarantee. Set at the paper's default value.
// Values used in the large space mode:
static constexpr int ug2HiThreshLargeSpace = 16;  // Num of solutions to enumerate
static constexpr int ug2BatchLargeSpace = 16;  // Num of solutions to cache
static constexpr int ug2HashBitsLargeSpace
    = 10;  // Num of XORs to add to the solver, also cap of the bsat() search

bool VlRandomizerState::estimateParameters(VlSolverSession& sess, VlRNG& rngr)
    VL_REQUIRES(sess.m_mutex) {
    std::iostream& solver = sess.os();
    // Below formulas are taken from the UniGen2 paper, Sec. 4, Algorithm 1
    const double pivot = ceil(4.03 * pow((1 + 1 / ug2Kappa), 2));
    m_ug2.hiThresh = static_cast<int>(ceil(1 + sqrt(2) * (1 + ug2Kappa) * pivot));
    m_ug2.loThresh = static_cast<int>(floor(pivot / (sqrt(2) * (1 + ug2Kappa))));

    // A space so small can never reach loThresh, so enumerate it whole instead.
    // push/pop keeps bsat() blocking clauses out of that search.
    sess.push();
    std::vector<Witness> tinyWitnesses;
    const int tinyCellSize = bsat(sess, 61, tinyWitnesses);
    sess.pop();
    if (tinyCellSize < 0) return false;
    if (tinyCellSize >= 1 && tinyCellSize <= 60) {
        m_ug2.hashBits = 0;
        m_ug2.loThresh = tinyCellSize;  // batch = the whole enumerated set
        m_ug2.hiThresh = tinyCellSize + 1;
        return true;
    }

    int totalBits = 0;
    for (const auto& var : m_vars) totalBits += var.second->totalWidth();
    int solCount = 0;
    // Cap the search with ug2HashBitsLargeSpace: Larger spaces cannot be hashed in useful
    // time, so stop and just use fixed number of XORs. Limit set empirically from measured solve
    // times.
    const int iMax = totalBits < ug2HashBitsLargeSpace ? totalBits : ug2HashBitsLargeSpace;
    std::vector<Witness> witnesses;  // Reused across trials; bsat() clears it
    for (int i = 1; i <= iMax; ++i) {
        sess.push();
        unigenXors(solver, rngr, i);
        const int bound = 61;
        solCount = bsat(sess, bound, witnesses);
        if (solCount < 0) {
            sess.pop();
            return false;
        }
        if (solCount >= 1 && solCount < bound) {
            m_ug2.hashBits
                = static_cast<int>(round(log2(solCount) + i + log2(1.8)
                                         - log2(pivot)));  // formula taken from the Unigen2 paper
            sess.pop();
            return true;
        }
        sess.pop();
    }
    m_ug2.isLargeSpace = true;
    m_ug2.hashBits = ug2HashBitsLargeSpace;
    m_ug2.hiThresh = ug2HiThreshLargeSpace;
    return true;
}

bool VlRandomizerState::generateSamples(VlSolverSession& sess, VlRNG& rngr)
    VL_REQUIRES(sess.m_mutex) {
    std::iostream& solver = sess.os();
    // Try whichever of hashBits number worked last call first
    // (UniGen2 Sec. 4, "leapfrogging" in spirit but without weakening guarantees).
    // On a large space no cell was ever enumerable, so just try most hash bits first for the
    // smallest cell.
    const int lowestCount = m_ug2.hashBits - 2;
    int candidates[3] = {lowestCount, lowestCount + 1, lowestCount + 2};
    if (m_ug2.isLargeSpace) {
        candidates[0] = m_ug2.hashBits;
        candidates[1] = m_ug2.hashBits - 1;
        candidates[2] = m_ug2.hashBits - 2;
    } else if (m_ug2.lastSuccessI >= 0) {
        std::swap(candidates[0], candidates[m_ug2.lastSuccessI - lowestCount]);
    }

    std::vector<Witness> witnesses;  // Reused across candidates; bsat() clears it
    for (int t = 0; t < 3; ++t) {
        const int i = candidates[t];
        if (i < 0) continue;  // hashBits below 2 leaves fewer than three counts to try

        sess.push();
        unigenXors(solver, rngr, i);
        const int solCount
            = bsat(sess, m_ug2.hiThresh, witnesses, m_ug2.isLargeSpace ? &rngr : nullptr);
        // Cut short by a resource limit, so no later check of the session is answered
        if (sess.cut()) {
            sess.pop();
            break;
        }
        if (m_ug2.loThresh <= solCount && (solCount < m_ug2.hiThresh || m_ug2.isLargeSpace)) {
            m_ug2.lastSuccessI = i;
            const int take
                = m_ug2.isLargeSpace ? std::min(ug2BatchLargeSpace, solCount) : m_ug2.loThresh;
            // Pick them at random rather than the first ones enumerated -
            // partial Fisher-Yates, so the picks stay distinct.
            m_ug2.loThreshWitnesses.clear();
            std::vector<int> indices(witnesses.size());
            for (size_t k = 0; k < indices.size(); ++k) indices[k] = static_cast<int>(k);
            for (int k = 0; k < take; ++k) {
                const size_t pick
                    = static_cast<size_t>(k) + (VL_RANDOM_RNG_I(rngr) % (indices.size() - k));
                std::swap(indices[k], indices[pick]);
                m_ug2.loThreshWitnesses.push_back(std::move(witnesses[indices[k]]));
            }
            sess.pop();
            return true;
        }
        sess.pop();
    }
    m_ug2.lastSuccessI = -1;
    return false;
}

// Whether name is that of a variable holding the sizes of the elements of an array of arrays,
// as V3SolverSmt's elemSizesVarName() gives it, made unique with "__<n>" for a member object's.
// Another variable taken for one only keeps its size solve from being skipped.
bool VlRandomizerState::isElemSizesName(const std::string& name) {
    static const std::string suffix = "_elem_sizes";
    size_t end = name.size();
    const size_t unique = name.rfind("__");
    if (unique != std::string::npos && unique + 2 < end
        && std::all_of(name.begin() + unique + 2, name.end(),
                       [](char c) { return std::isdigit(static_cast<unsigned char>(c)); })) {
        end = unique;
    }
    return end >= suffix.size() && name.compare(end - suffix.size(), suffix.size(), suffix) == 0;
}

bool VlRandomizerState::sizesFixed() const {
    // The sizes of the elements of an array of arrays are not sizes of this solve: the final
    // solve gives them, after it, so this solve cannot show that they have a single value
    for (const auto& var : m_vars) {
        if (isElemSizesName(var.first)) return false;
    }
    // The hard constraints in force give each size a single value (see fastTargets)
    std::unordered_map<const void*, FastTarget> targets;
    fastTargets(targets, false, nullptr);
    return std::all_of(m_sizeVars.begin(), m_sizeVars.end(), [&](const std::string& name) {
        const auto it = m_vars.find(name);
        if (it == m_vars.end()) return false;
        const auto targetIt = targets.find(it->second->datap(0));
        return targetIt != targets.end() && targetIt->second.count == 1;
    });
}

bool VlRandomizerState::solveDiversity(VlRNG& rngr, VlSolverSession& sess,
                                       const std::set<std::string>* fixedp,
                                       const std::vector<std::string>* uniqueExprsp)
    VL_REQUIRES(sess.m_mutex) {
    // The model is already read. Only sizes are written in this solve, so if every size
    // is fixed there is nothing to spread here. Earlier solve-before layers are separate.
    if (m_sizeSolve && sizesFixed()) return false;
    const uint64_t writes = m_modelWrites;
    // Each variable and array element, but those in fixedp, already pinned
    std::vector<PinTerm> terms;
    // The solve of the array sizes spreads also the variables that follow others: it keeps no
    // value of theirs, so leaving them out there would change no result, only the cost
    const std::unordered_set<const void*>* const definedp = m_sizeSolve ? nullptr : &definedVars();
    for (const auto& var : m_vars) {
        if (fixedp && fixedp->count(var.first)) continue;
        // Nor a scalar that follows others (see definedVars); an array may have no element
        if (definedp && !var.second->dimension() && definedp->count(var.second->datap(0))) {
            continue;
        }
        // Nor one with rand_mode off, which keeps its value (IEEE 1800-2023 18.8)
        if (isFrozenVar(var.first, *var.second)) continue;
        // The solve of the array sizes keeps only the sizes, and spreads no element: those it
        // holds are of the old sizes, which the final solve picks again. It spreads the other
        // variables, though not kept, so a size equal to one takes its range (fastTargets).
        if (m_sizeSolve && var.second->dimension()) continue;
        const int width = var.second->width();
        for (int j = 0; j < var.second->elementCount(); ++j) {
            terms.push_back({var.second.get(), j, 0, width, static_cast<int>(terms.size())});
        }
    }
    if (terms.empty()) return false;
    if (spreadTerms(rngr, sess, std::move(terms), uniqueExprsp) && !applyModel(sess)) {
        m_spreadFailed = true;
    }
    return m_modelWrites != writes;
}

// The ranges of target in the ordered coordinates of a variable of its width signed if
// isSigned: those of the other signedness have the sign bit flipped, splitting a range across it
VlRandomizerState::FastRanges VlRandomizerState::fastRecoded(const FastTarget& target,
                                                             bool isSigned) {
    if (target.isSigned == isSigned) return target.ranges;
    const QData sign = QData{1} << (target.width - 1);
    FastRanges recoded;
    for (const FastRange& range : target.ranges) {
        FastRange part = range;
        if ((range.lo & sign) != (range.hi & sign)) {
            part.lo = range.lo ^ sign;
            part.hi = (sign - 1) ^ sign;
            recoded.push_back(part);
            part.lo = sign;
            part.hi = range.hi;
        }
        part.lo ^= sign;
        part.hi ^= sign;
        recoded.push_back(part);
    }
    return fastUnion(recoded);
}

// Whether ranges and others are the same
bool VlRandomizerState::fastSameRanges(const FastRanges& ranges, const FastRanges& others) {
    if (&ranges == &others) return true;
    if (ranges.size() != others.size()) return false;
    for (size_t i = 0; i < ranges.size(); ++i) {
        const FastRange& range = ranges[i];
        const FastRange& other = others[i];
        if (range.lo != other.lo || range.hi != other.hi || range.weight != other.weight
            || range.scale != other.scale) {
            return false;
        }
    }
    return true;
}

// The variables spread_defined marked that spreading leaves out, computed once per constraint
// setup. Those aliases equate are one class. A class with a definition, a function of the
// variables it reads, follows them, unless the definitions of the classes it reads,
// transitively, read it back: those of a cycle would follow none, so they are spread. So is a
// class with no definition. The ranges of a variable that follows are not targeted: they hold,
// and its values are those of the solutions the variables it reads take.
const std::unordered_set<const void*>& VlRandomizerState::definedVars() const {
    if (m_definedValid) return m_definedCache;
    m_definedValid = true;
    std::unordered_set<const void*>& result = m_definedCache;
    result.clear();
    if (m_defined.empty()) return result;
    // Each variable towards its class's representative, compressed as found
    std::unordered_map<const void*, const void*> parents;
    const auto classOf = [&](const void* varp) {
        const void* rootp = varp;
        for (auto it = parents.find(rootp); it != parents.end(); it = parents.find(rootp)) {
            rootp = it->second;
        }
        while (varp != rootp) {
            const void*& parentr = parents[varp];
            varp = parentr;
            parentr = rootp;
        }
        return rootp;
    };
    for (const Defined& defined : m_defined) {
        const void* const fromp = classOf(defined.varp);
        const void* const top = defined.alias ? classOf(defined.readps.front()) : fromp;
        if (fromp != top) parents.emplace(fromp, top);
    }
    std::unordered_map<const void*, std::vector<const void*>> readps;  // Of each class defined
    for (const Defined& defined : m_defined) {
        if (defined.alias) continue;
        std::vector<const void*>& reads = readps[classOf(defined.varp)];
        for (const void* const readp : defined.readps) reads.push_back(classOf(readp));
    }
    std::unordered_set<const void*> following;  // The classes found to follow others
    // Tarjan's strongly connected components of the classes defined, each read an edge, with
    // a stack of the classes being visited and the next of their reads: a class in one alone,
    // reading no class of its own, is on no cycle
    std::unordered_map<const void*, std::pair<int, int>> order;  // Index, lowest index reached
    std::vector<const void*> stack;
    std::unordered_set<const void*> onStack;
    std::unordered_set<const void*> selfRead;
    std::vector<std::pair<const void*, size_t>> visiting;
    const auto enter = [&](const void* classp) {
        const int index = static_cast<int>(order.size());
        order[classp] = {index, index};
        stack.push_back(classp);
        onStack.insert(classp);
        visiting.emplace_back(classp, 0);
    };
    for (const auto& entry : readps) {
        if (order.count(entry.first)) continue;
        enter(entry.first);
        while (!visiting.empty()) {
            const void* const classp = visiting.back().first;
            const std::vector<const void*>& reads = readps.find(classp)->second;
            if (visiting.back().second < reads.size()) {
                const void* const readp = reads[visiting.back().second++];
                if (readp == classp) selfRead.insert(classp);
                if (!readps.count(readp)) continue;
                if (!order.count(readp)) {
                    enter(readp);
                } else if (onStack.count(readp)) {
                    order[classp].second = std::min(order[classp].second, order[readp].first);
                }
                continue;
            }
            visiting.pop_back();
            if (!visiting.empty()) {
                std::pair<int, int>& parentr = order[visiting.back().first];
                parentr.second = std::min(parentr.second, order[classp].second);
            }
            if (order[classp].second != order[classp].first) continue;
            const bool alone = stack.back() == classp;
            const void* memberp;
            do {
                memberp = stack.back();
                stack.pop_back();
                onStack.erase(memberp);
            } while (memberp != classp);
            if (alone && !selfRead.count(classp)) following.insert(classp);
        }
    }
    // Nor does a class reading, directly or through others, one spread_opaque marked, which may
    // read it back
    std::unordered_map<const void*, std::vector<const void*>> readers;  // Of each class read
    for (const auto& entry : readps) {
        for (const void* const readp : entry.second) readers[readp].push_back(entry.first);
    }
    std::vector<const void*> pending;
    std::unordered_set<const void*> reaching;  // The classes found reading one marked opaque
    for (const void* const varp : m_opaque) {
        const void* const classp = classOf(varp);
        if (reaching.insert(classp).second) pending.push_back(classp);
    }
    while (!pending.empty()) {
        const void* const classp = pending.back();
        pending.pop_back();
        following.erase(classp);
        const auto it = readers.find(classp);
        if (it == readers.end()) continue;
        for (const void* const readerp : it->second) {
            if (reaching.insert(readerp).second) pending.push_back(readerp);
        }
    }
    for (const Defined& defined : m_defined) {
        if (!following.count(classOf(defined.varp))) continue;
        result.insert(defined.varp);
        if (defined.alias) result.insert(defined.readps.front());
    }
    return result;
}

// Into targetsr, each scalar's values by its range constraints, as nextFast reads them, where
// they narrow it: those of its whole width, but soft ones, which may be dropped, and dist
// ones, whose weights a uniform value would not follow. Variables with rand_mode off are not
// spread anyway. Also those of members through class handles and of the elements of arrays
// (see spread_begin): of arrays of the class only if many, for spreading many terms.
void VlRandomizerState::fastTargets(std::unordered_map<const void*, FastTarget>& targetsr,
                                    bool many, const std::vector<bool>* activeGuardsp) const {
    const auto add = [&](const FastConstraint& constraint) {
        if (constraint.isSoft || constraint.isDist || constraint.viewLsb
            || constraint.viewWidth != constraint.width) {
            return;
        }
        // Under a guard, only if the tied selector takes its branch
        if (constraint.guard != -1
            && (!activeGuardsp || constraint.guard < 0
                || static_cast<size_t>(constraint.guard) >= activeGuardsp->size()
                || !(*activeGuardsp)[constraint.guard])) {
            return;
        }
        const auto it = targetsr.find(constraint.datap);
        if (it == targetsr.end()) {
            targetsr.emplace(constraint.datap,
                             FastTarget{FastSharedRanges{fastUnion(constraint.ranges)},
                                        constraint.width, constraint.isSigned, 0});
        } else if (it->second.isSigned == constraint.isSigned) {
            // The views of the whole of one variable have its signedness (see fastDomains)
            it->second.ranges
                = FastSharedRanges{fastIntersect(it->second.ranges, fastUnion(constraint.ranges))};
        }
    };
    for (const FastConstraint& constraint : m_fastConstraints) add(constraint);
    for (const FastConstraint& constraint : m_spreadConstraints) {
        if (constraint.always || many) add(constraint);
    }
    // While the layers of an order are solved, a variable one constrained equal to another
    // ranged takes its range, as their intersection if both are ranged, in the ordered
    // coordinates of the one narrowed. Ranges a variable or its partner already has are
    // shared rather than made again, as are those recoded for the other signedness (see
    // fastRecoded, which is its own inverse), so many variables equal to one hold its ranges
    // once.
    if (m_aliasesOn) {
        // Of ranges held, those recoded for the other signedness, keeping both alive
        std::unordered_map<const FastRanges*, std::pair<FastSharedRanges, FastSharedRanges>>
            recodings;
        const auto recodedShared = [&](const FastTarget& target, bool isSigned) {
            if (target.isSigned == isSigned) return target.ranges;
            const auto it = recodings.find(&target.ranges.get());
            if (it != recodings.end()) return it->second.second;
            const FastSharedRanges recoded{fastRecoded(target, isSigned)};
            recodings.emplace(&target.ranges.get(), std::make_pair(target.ranges, recoded));
            recodings.emplace(&recoded.get(), std::make_pair(recoded, target.ranges));
            return recoded;
        };
        for (const std::pair<const void*, const void*>& alias : m_spreadAliases) {
            const auto firstIt = targetsr.find(alias.first);
            const auto secondIt = targetsr.find(alias.second);
            if (firstIt == targetsr.end() && secondIt == targetsr.end()) continue;
            if (secondIt == targetsr.end()) {
                targetsr.emplace(alias.second, firstIt->second);
            } else if (firstIt == targetsr.end()) {
                targetsr.emplace(alias.first, secondIt->second);
            } else {
                FastTarget& firstr = firstIt->second;
                FastTarget& secondr = secondIt->second;
                const FastSharedRanges partner = recodedShared(secondr, firstr.isSigned);
                FastRanges narrowed = fastIntersect(firstr.ranges, partner);
                if (fastSameRanges(narrowed, partner)) {
                    firstr.ranges = partner;
                } else if (!fastSameRanges(narrowed, firstr.ranges)) {
                    firstr.ranges = FastSharedRanges{std::move(narrowed)};
                }
                secondr.ranges = recodedShared(firstr, secondr.isSigned);
            }
        }
    }
    // Of each ranges held, shared by aliases, their count of values and whether it is exact,
    // counted once
    std::unordered_map<const FastRanges*, std::pair<QData, bool>> counts;
    for (auto it = targetsr.begin(); it != targetsr.end();) {
        FastTarget& target = it->second;
        const auto emplaced = counts.emplace(&target.ranges.get(),
                                             std::make_pair(QData{0}, !target.ranges.empty()));
        std::pair<QData, bool>& countr = emplaced.first->second;
        if (emplaced.second) {
            for (const FastRange& range : target.ranges) {
                const QData size = range.hi - range.lo + 1;  // 0 for all 2^64 values
                countr.second = countr.second && size && countr.first + size > countr.first;
                countr.first += size;
            }
        }
        target.count = countr.first;
        bool narrows = countr.second;
        if (target.width < 64) narrows = narrows && target.count < (QData{1} << target.width);
        it = narrows ? std::next(it) : targetsr.erase(it);
    }
}

std::vector<bool>
VlRandomizerState::activeGuards(const std::unordered_map<const void*, QData>& tied) const {
    std::vector<bool> active(m_spreadGuards.size(), false);
    bool decided = true;  // Whether a guard of the current chain was taken, or none can be
    for (size_t i = 0; i < m_spreadGuards.size(); ++i) {
        const FastConstraint& guard = m_spreadGuards[i];
        if (guard.chainStart) decided = false;
        if (decided) continue;
        if (guard.otherwise) {
            active[i] = true;
            decided = true;
            continue;
        }
        // A selector not tied here leaves the chain's branch unknown
        const auto it = tied.find(guard.datap);
        if (it == tied.end()) {
            decided = true;
        } else {
            // In the ordered coordinates of the ranges
            const QData key
                = guard.isSigned ? it->second ^ (QData{1} << (guard.width - 1)) : it->second;
            for (const FastRange& range : guard.ranges) {
                if (range.lo <= key && key <= range.hi) {
                    active[i] = true;
                    decided = true;
                    break;
                }
            }
        }
    }
    return active;
}

// Number of values of ranges, sorted and disjoint, of a variable of at most 63 bits
QData VlRandomizerState::rangesCount(const FastRanges& ranges) {
    QData count = 0;
    for (const FastRange& range : ranges) count += range.hi - range.lo + 1;
    return count;
}

// The values the unguarded targets of the array at basep allow each element, else all
VlRandomizerState::FastRanges
VlRandomizerState::rowDomain(const std::unordered_map<const void*, FastTarget>& unguarded,
                             const void* basep, int width) {
    const auto it = unguarded.find(basep);
    if (it != unguarded.end() && it->second.width == width) return it->second.ranges;
    return FastRanges{{0, VL_MASK_Q(width), 1, 1}};
}

// Of a row chain whose selector no dist draws, its guards chainBegin to end, the branch
// taken into branchr, or end - chainBegin if none, each by its share of the solutions; false if
// none has any
bool VlRandomizerState::pickRowShare(VlRNG& rngr, const std::vector<FastRanges>& branchValues,
                                     size_t chainBegin, size_t end,
                                     const std::vector<std::vector<size_t>>& guardTargets,
                                     const std::unordered_map<const void*, FastTarget>& unguarded,
                                     size_t& branchr) const {
    branchr = 0;
    // Each branch by its share of the solutions (IEEE 1800-2023 18.5.9): the
    // selector's values taking it times, for each row a branch targets, the values
    // its targets there allow each of its elements, to the power of their number
    std::vector<double> logs;
    for (const FastRanges& taking : branchValues) {
        const QData count = rangesCount(taking);
        logs.push_back(count ? std::log2(static_cast<double>(count))
                             : -std::numeric_limits<double>::infinity());
    }
    // The rows targeted, with their values in each branch, in registration order: a chain
    // targets the row of its own iteration, so the search is of one row
    struct Row final {
        const FastConstraint* firstp;
        std::vector<FastRanges> ranges;  // Per branch, of its targets
        std::vector<bool> targeted;  // Per branch
    };
    std::vector<Row> rows;
    for (size_t i = chainBegin; i < end; ++i) {
        for (const size_t t : guardTargets[i]) {
            const FastConstraint& target = m_rowTargets[t];
            auto rowIt = std::find_if(rows.begin(), rows.end(), [&](const Row& row) {
                return row.firstp->base == target.base && row.firstp->ordinal == target.ordinal
                       && row.firstp->count == target.count;
            });
            if (rowIt == rows.end()) {
                rows.push_back({&target, std::vector<FastRanges>(logs.size()),
                                std::vector<bool>(logs.size(), false)});
                rowIt = std::prev(rows.end());
            }
            Row& row = *rowIt;
            const size_t b = i - chainBegin;
            const FastRanges ranges = fastUnion(target.ranges);
            row.ranges[b] = row.targeted[b] ? fastIntersect(row.ranges[b], ranges) : ranges;
            row.targeted[b] = true;
        }
    }
    for (const Row& row : rows) {
        const FastRanges base = rowDomain(unguarded, row.firstp->base, row.firstp->width);
        for (size_t b = 0; b < logs.size(); ++b) {
            const FastRanges allowed = row.targeted[b] ? fastIntersect(base, row.ranges[b]) : base;
            const QData count = rangesCount(allowed);
            const double bits = row.firstp->width >= VL_QUADSIZE ? 64.0
                                : count ? std::log2(static_cast<double>(count))
                                        : -std::numeric_limits<double>::infinity();
            logs[b] += static_cast<double>(row.firstp->count) * bits;
        }
    }
    const double top = *std::max_element(logs.begin(), logs.end());
    if (std::isinf(top)) return false;
    double total = 0;
    for (double& weight : logs) {
        weight = std::exp2(weight - top);
        total += weight;
    }
    double pick = static_cast<double>(VL_RANDOM_RNG_Q(rngr) >> 11)
                  * (total / static_cast<double>(QData{1} << 53));
    while (branchr + 1 < logs.size() && (pick >= logs[branchr] || logs[branchr] <= 0)) {
        pick -= logs[branchr];
        ++branchr;
    }
    while (logs[branchr] <= 0) --branchr;  // Past the last branch with solutions
    return true;
}

bool VlRandomizerState::termElement(const PinTerm& term, ElemKey& keyr) {
    const int width = term.varp->width();
    if (!term.varp->dimension() || term.lsb || term.width != width || width > VL_QUADSIZE) {
        return false;
    }
    // Of the storage of the C type holding the element
    const ptrdiff_t bytes = width <= VL_BYTESIZE    ? sizeof(CData)
                            : width <= VL_SHORTSIZE ? sizeof(SData)
                            : width <= VL_IDATASIZE ? sizeof(IData)
                                                    : sizeof(QData);
    const char* const basep = static_cast<const char*>(term.varp->VlRandomVar::datap(0));
    keyr = ElemKey{
        basep,
        static_cast<int>((static_cast<const char*>(term.varp->datap(term.elem)) - basep) / bytes)};
    return true;
}

void VlRandomizerState::drawRowGuards(VlRNG& rngr, const std::vector<PinTerm>& terms,
                                      const std::unordered_map<const void*, FastTarget>& unguarded,
                                      RowTies& tiesr) const {
    const auto domainOf
        = [&](const void* basep, int width) { return rowDomain(unguarded, basep, width); };
    // The elements that are whole terms
    std::unordered_set<ElemKey, ElemKeyHash> elements;
    for (const PinTerm& term : terms) {
        ElemKey key;
        if (termElement(term, key)) elements.insert(key);
    }
    // The targets of each guard, in registration order
    std::vector<std::vector<size_t>> guardTargets(m_rowGuards.size());
    for (size_t t = 0; t < m_rowTargets.size(); ++t) {
        const int guard = m_rowTargets[t].guard;
        if (guard >= 0 && static_cast<size_t>(guard) < m_rowGuards.size()) {
            guardTargets[guard].push_back(t);
        }
    }
    for (size_t begin = 0; begin < m_rowGuards.size();) {
        size_t end = begin + 1;
        while (end < m_rowGuards.size() && !m_rowGuards[end].chainStart) ++end;
        const FastConstraint& sel = m_rowGuards[begin];
        const ElemKey selKey{sel.base, sel.ordinal};
        const int chain = static_cast<int>(begin);
        const size_t chainBegin = begin;
        begin = end;
        if (!elements.count(selKey) || sel.width >= VL_QUADSIZE) continue;
        // The values of the selector taking each branch, of those its unguarded targets allow
        const FastRanges domain = domainOf(sel.base, sel.width);
        std::vector<FastRanges> branchValues;
        FastRanges before;  // Values taking a branch before
        for (size_t i = chainBegin; i < end; ++i) {
            const FastConstraint& guard = m_rowGuards[i];
            branchValues.push_back(
                guard.otherwise
                    ? fastSubtract(domain, before)
                    : fastSubtract(fastIntersect(domain, fastUnion(guard.ranges)), before));
            if (!guard.otherwise) {
                FastRanges all = before;
                all.insert(all.end(), guard.ranges.begin(), guard.ranges.end());
                before = fastUnion(std::move(all));
            }
        }
        // Of a selector a dist draws, the value it drew (IEEE 1800-2023 18.5.3), else none:
        // its branches' shares are not counted
        size_t branch = 0;
        QData value = 0;
        if (sel.drawn) {
            const auto varIt = m_vars.find(m_rowGuardNames[chainBegin]);
            if (varIt == m_vars.end()) continue;
            const auto drawnIt
                = m_distValues.find(varIt->second->elementName(static_cast<IData>(sel.ordinal)));
            if (drawnIt == m_distValues.end()) continue;
            value = drawnIt->second;
            const QData key = sel.isSigned ? value ^ (QData{1} << (sel.width - 1)) : value;
            while (
                branch < branchValues.size()
                && !std::any_of(
                    branchValues[branch].begin(), branchValues[branch].end(),
                    [&](const FastRange& range) { return range.lo <= key && key <= range.hi; })) {
                ++branch;
            }
        } else {
            // No branch, if the chain has no 'else'
            if (!m_rowGuards[end - 1].otherwise) {
                branchValues.push_back(fastSubtract(domain, before));
            }
            if (!pickRowShare(rngr, branchValues, chainBegin, end, guardTargets, unguarded,
                              branch)) {
                continue;
            }
            const FastRanges& taking = branchValues[branch];
            value = fastTargetValue(rngr, FastTarget{FastSharedRanges{taking}, sel.width,
                                                     sel.isSigned, rangesCount(taking)});
        }
        // A selector its dist draws may select the rows of several chains, each by the value
        // drawn, which the dist's pick holds: its tie is of the last of them, so dropping it
        // drops that chain's targets only, while those of the others still fit the value
        tiesr.selectors[selKey] = RowTie{value, chain};
        // The elements of the rows the branch taken targets, each to its range there
        if (branch >= end - chainBegin) continue;
        for (const size_t t : guardTargets[chainBegin + branch]) {
            const FastConstraint& target = m_rowTargets[t];
            const FastRanges ranges
                = fastIntersect(domainOf(target.base, target.width), fastUnion(target.ranges));
            for (int k = 0; k < target.count; ++k) {
                const ElemKey key{target.base, target.ordinal + k};
                const auto pair = tiesr.targets.emplace(
                    key, RowTarget{FastTarget{FastSharedRanges{ranges}, target.width,
                                              target.isSigned, 0},
                                   chain, target.isDist});
                if (!pair.second) {
                    pair.first->second.target.ranges = FastSharedRanges{
                        fastIntersect(pair.first->second.target.ranges, ranges)};
                    pair.first->second.dist |= target.isDist;
                }
            }
        }
    }
    // Each target's count of values; one allowing none or every value narrows nothing
    for (auto it = tiesr.targets.begin(); it != tiesr.targets.end();) {
        FastTarget& target = it->second.target;
        target.count = rangesCount(target.ranges);
        const bool narrows = target.count && target.width < VL_QUADSIZE
                             && target.count < (QData{1} << target.width);
        it = narrows || it->second.dist ? std::next(it) : tiesr.targets.erase(it);
    }
}

void VlRandomizerState::drawGuards(VlRNG& rngr, const std::vector<PinTerm>& terms,
                                   const std::unordered_map<const void*, FastTarget>& unguarded,
                                   std::unordered_map<const void*, QData>& tiedr) const {
    // Number of values of ranges, sorted and disjoint, of a variable of at most 63 bits
    const auto fastCount = [](const FastRanges& ranges) {
        QData count = 0;
        for (const FastRange& range : ranges) count += range.hi - range.lo + 1;
        return count;
    };
    // The whole scalars and whole elements spread, by storage (see fastTargets)
    std::unordered_map<const void*, size_t> termCounts;
    std::unordered_map<const void*, int> scalarWidths;
    for (const PinTerm& term : terms) {
        if (term.lsb || term.width != term.varp->width()) continue;
        if (term.varp->dimension()) {
            ++termCounts[term.varp->VlRandomVar::datap(0)];
        } else {
            ++termCounts[term.varp->datap(0)];
            scalarWidths[term.varp->datap(0)] = term.width;
        }
    }
    // The values a variable's unguarded targets allow, else all its values, which width of
    // 64 bits leaves uncounted
    const auto domainOf = [&](const void* datap, int width) {
        const auto it = unguarded.find(datap);
        if (it != unguarded.end() && it->second.width == width) return it->second.ranges.get();
        return FastRanges{{0, VL_MASK_Q(width), 1, 1}};
    };
    // The scalars of rand_mode off
    std::unordered_set<const void*> frozen;
    for (const auto& var : m_vars) {
        if (!var.second->dimension() && isFrozenVar(var.first, *var.second)) {
            frozen.emplace(var.second->datap(0));
        }
    }
    // The dist of each variable dists constrain, if one (see fast_dist_pick), else nullptr
    std::unordered_map<const void*, const FastConstraint*> dists;
    for (const FastConstraint& constraint : m_fastConstraints) {
        if (!constraint.isDist) continue;
        const auto pair = dists.emplace(constraint.datap, &constraint);
        if (!pair.second) pair.first->second = nullptr;
    }
    // The targets of each guard, in registration order: one pass, not one per chain
    std::vector<std::vector<size_t>> guardTargets(m_spreadGuards.size());
    for (size_t t = 0; t < m_spreadConstraints.size(); ++t) {
        const int guard = m_spreadConstraints[t].guard;
        if (guard >= 0 && static_cast<size_t>(guard) < m_spreadGuards.size()) {
            guardTargets[guard].push_back(t);
        }
    }
    for (size_t begin = 0; begin < m_spreadGuards.size();) {
        size_t end = begin + 1;
        while (end < m_spreadGuards.size() && !m_spreadGuards[end].chainStart) ++end;
        // The selector, the one scalar all conditions of the chain read (see
        // FastConstraintBuilder::buildGuardedSpread), spread here
        const FastConstraint* selp = nullptr;
        bool single = true;
        for (size_t i = begin; i < end; ++i) {
            const FastConstraint& guard = m_spreadGuards[i];
            if (guard.otherwise) continue;
            if (!selp) {
                selp = &guard;
            } else if (guard.datap != selp->datap || guard.width != selp->width
                       || guard.isSigned != selp->isSigned) {
                single = false;
            }
        }
        const auto widthIt = selp ? scalarWidths.find(selp->datap) : scalarWidths.end();
        // A selector of rand_mode off keeps its value (IEEE 1800-2023 18.8), which takes its
        // branch
        if (selp && single && widthIt == scalarWidths.end() && selp->width < VL_QUADSIZE
            && frozen.count(selp->datap)) {
            tiedr[selp->datap]
                = readVarValueU64(selp->datap, selp->width) & VL_MASK_Q(selp->width);
            begin = end;
            continue;
        }
        if (!selp || !single || widthIt == scalarWidths.end() || widthIt->second != selp->width
            || selp->width == VL_QUADSIZE || tiedr.count(selp->datap)) {
            // Else no branch is taken, and none of its targets applies
            begin = end;
            continue;
        }
        // A selector with a dist of its own takes the value the dist drew (see fast_dist_pick),
        // so each branch is taken as often as the dist's weights give (IEEE 1800-2023
        // 18.5.3), not by the shares; with no single draw recorded, or of a chain whose
        // shares are not counted, with its dist off, no branch is taken
        const auto distIt = dists.find(selp->datap);
        if (distIt != dists.end() || m_spreadGuards[begin].drawn) {
            const FastConstraint* const distp = distIt != dists.end() ? distIt->second : nullptr;
            if (distp && distp->hasProposal && distp->viewWidth == selp->width
                && distp->isSigned == selp->isSigned) {
                tiedr[selp->datap] = selp->isSigned
                                         ? distp->proposal ^ (QData{1} << (selp->width - 1))
                                         : distp->proposal;
            }
            begin = end;
            continue;
        }
        // Each branch: the selector's values taking it, and the log2 of the number of its
        // solutions: those values times, for each variable a branch targets, the values its
        // targets there allow to the power of its terms
        const FastRanges domain = domainOf(selp->datap, selp->width);
        std::vector<FastRanges> branchValues;
        std::vector<double> logs;
        FastRanges before;  // Values taking a branch before
        for (size_t i = begin; i < end; ++i) {
            const FastConstraint& guard = m_spreadGuards[i];
            FastRanges taking
                = guard.otherwise
                      ? fastSubtract(domain, before)
                      : fastSubtract(fastIntersect(domain, fastUnion(guard.ranges)), before);
            if (!guard.otherwise) {
                FastRanges all = before;
                all.insert(all.end(), guard.ranges.begin(), guard.ranges.end());
                before = fastUnion(std::move(all));
            }
            const QData count = fastCount(taking);
            logs.push_back(count ? std::log2(static_cast<double>(count))
                                 : -std::numeric_limits<double>::infinity());
            branchValues.push_back(std::move(taking));
        }
        // No branch, if the chain has no 'else'
        if (!m_spreadGuards[end - 1].otherwise) {
            FastRanges taking = fastSubtract(domain, before);
            const QData count = fastCount(taking);
            logs.push_back(count ? std::log2(static_cast<double>(count))
                                 : -std::numeric_limits<double>::infinity());
            branchValues.push_back(std::move(taking));
        }
        // The variables the branches target, with their values in each
        struct Targeted final {
            int width;
            std::vector<FastRanges> ranges;  // Per branch, of its targets, else empty
            std::vector<bool> targeted;  // Per branch
        };
        std::unordered_map<const void*, Targeted> targeted;
        std::vector<const void*> order;  // Of targeted, in the order registered, as sums depend
        // The targets of the chain's guards, registered after each guard, so in order
        std::vector<const FastConstraint*> chainTargets;
        for (size_t i = begin; i < end; ++i) {
            for (const size_t t : guardTargets[i]) chainTargets.push_back(&m_spreadConstraints[t]);
        }
        for (const FastConstraint* const constraintp : chainTargets) {
            const FastConstraint& constraint = *constraintp;
            if (constraint.isDist || constraint.viewLsb || constraint.viewWidth != constraint.width
                || constraint.width > VL_QUADSIZE || !termCounts.count(constraint.datap)) {
                continue;
            }
            const size_t branch = constraint.guard - begin;
            auto pair = targeted.emplace(constraint.datap, Targeted{});
            Targeted& target = pair.first->second;
            if (pair.second) {
                order.push_back(constraint.datap);
                target.width = constraint.width;
                target.ranges.resize(logs.size());
                target.targeted.resize(logs.size(), false);
            }
            if (target.width != constraint.width) continue;
            const FastRanges ranges = fastUnion(constraint.ranges);
            target.ranges[branch]
                = target.targeted[branch] ? fastIntersect(target.ranges[branch], ranges) : ranges;
            target.targeted[branch] = true;
        }
        for (const void* const datap : order) {
            const Targeted& target = targeted.at(datap);
            const FastRanges base = domainOf(datap, target.width);
            const double power = static_cast<double>(termCounts.at(datap));
            for (size_t branch = 0; branch < logs.size(); ++branch) {
                const FastRanges allowed
                    = target.targeted[branch] ? fastIntersect(base, target.ranges[branch]) : base;
                // All 2^64 values of a 64-bit variable count as 2^64
                const QData count = fastCount(allowed);
                const double bits
                    = allowed.size() == 1 && allowed[0].lo == 0 && allowed[0].hi == ~QData{0}
                          ? 64.0
                      : count ? std::log2(static_cast<double>(count))
                              : -std::numeric_limits<double>::infinity();
                logs[branch] += power * bits;
            }
        }
        // A branch by its share of the solutions, then the selector uniform within it
        const double top = *std::max_element(logs.begin(), logs.end());
        if (std::isinf(top)) {
            begin = end;
            continue;
        }
        double total = 0;
        for (double& weight : logs) {
            weight = std::exp2(weight - top);
            total += weight;
        }
        double pick = static_cast<double>(VL_RANDOM_RNG_Q(rngr) >> 11)
                      * (total / static_cast<double>(QData{1} << 53));
        size_t branch = 0;
        while (branch + 1 < logs.size() && (pick >= logs[branch] || logs[branch] <= 0)) {
            pick -= logs[branch];
            ++branch;
        }
        while (logs[branch] <= 0) --branch;  // Past the last branch with solutions by rounding
        const FastRanges& taking = branchValues[branch];
        tiedr[selp->datap]
            = fastTargetValue(rngr, FastTarget{FastSharedRanges{taking}, selp->width,
                                               selp->isSigned, fastCount(taking)});
        begin = end;
    }
}

// A uniformly random value of target's ranges, decoded from their ordered coordinates: the
// ranges, from fastUnion and fastIntersect, are sorted and disjoint, so a uniform rank among
// their values names one value
QData VlRandomizerState::fastTargetValue(VlRNG& rngr, const FastTarget& target) {
    // A target of no values, as of the values of an enum that no total a sum reaches unwrapped
    // holds, ties as an untargeted term does
    if (!target.count) return VL_RANDOM_RNG_Q(rngr) & VL_MASK_Q(target.width);
    QData pick = vl_fastBelow(rngr, target.count);
    QData value = 0;
    for (const FastRange& range : target.ranges) {
        if (pick <= range.hi - range.lo) {
            value = range.lo + pick;
            break;
        }
        pick -= range.hi - range.lo + 1;
    }
    return target.isSigned ? value ^ (QData{1} << (target.width - 1)) : value;
}

// Of each term of a row chain, its chain, and whether it is the selector; a target of a dist
// is held at the value the dist's pick keeps, so is not tied, and leaves termsr
void VlRandomizerState::markRowTerms(std::vector<PinTerm>& termsr, const RowTies& ties) {
    std::vector<PinTerm> kept;
    kept.reserve(termsr.size());
    for (PinTerm& term : termsr) {
        ElemKey key;
        if (termElement(term, key)) {
            const auto selIt = ties.selectors.find(key);
            const auto targetIt = ties.targets.find(key);
            if (selIt != ties.selectors.end()) {
                term.row = selIt->second.chain;
                term.rowSelector = true;
            } else if (targetIt != ties.targets.end()) {
                if (targetIt->second.dist) continue;
                term.row = targetIt->second.chain;
            }
        }
        kept.push_back(term);
    }
    termsr.swap(kept);
}

bool VlRandomizerState::spreadTerms(VlRNG& rngr, VlSolverSession& sess, std::vector<PinTerm> terms,
                                    const std::vector<std::string>* uniqueExprsp, SpreadEnd* endp)
    VL_REQUIRES(sess.m_mutex) {
    // Tie each term, a variable, array element or part of one, to a random value via an
    // assumption literal and drop the literals that conflict with the constraints. Dropped
    // terms that can still change are split in halves that are tied again, down to single
    // bits, so free bits come out uniform and the surviving literals steer constrained ones
    // (value < N, #7563). A term that cannot (equal to another variable, or a solved size)
    // costs a check or two rather than one per bit, and wide data needs no per-bit literal
    // or XOR constraint.
    // The solver checks are bounded. When several wide parts of an element conflict and
    // the first one cannot change while the others keep their values, the element is
    // left as it is: it is likely one of a few constants, which random parts never fit,
    // so splitting would cost a check per part down to single bits. Past
    // diversityMaxChecks checks the literals kept so far are the result.
    // The groups of sums, which their terms are tied in after the others are, as one's
    // targets follow the sum the model then gives it: a variable it equals is spread first.
    // Their targets fit them, so they are not sampled as other terms are.
    // The elements prePinSums kept are drawn already
    if (!m_prePinned.empty()) {
        terms.erase(std::remove_if(terms.begin(), terms.end(),
                                   [&](const PinTerm& term) {
                                       return m_prePinned.count({term.varp, term.elem});
                                   }),
                    terms.end());
    }
    std::vector<SumGroup> sumGroups;
    if (!m_spreadSums.empty()) takeSumGroups(terms, sumGroups);
    size_t sumTerms = 0;
    for (const SumGroup& group : sumGroups) sumTerms += group.terms.size();
    // How each variable a group sums to is drawn, see sumTotals
    std::unordered_map<VarRowKey, TotalDraw, VarRowKeyHash> totals;
    if (!sumGroups.empty()) sumTotals(sumGroups, totals);
    // A random sample of the terms, past diversityMaxTerms
    if (terms.size() > diversityMaxTerms) {
        for (size_t i = 0; i < diversityMaxTerms; ++i) {
            std::swap(terms[i], terms[i + VL_RANDOM_RNG_I(rngr) % (terms.size() - i)]);
        }
        terms.resize(diversityMaxTerms);
    }
    std::iostream& os = sess.os();
    const auto emitTerm = [&](const PinTerm& term) {
        const bool whole = term.width == term.varp->width();
        if (!whole) os << " ((_ extract " << term.lsb + term.width - 1 << ' ' << term.lsb << ')';
        term.varp->emitElement(os, term.elem);
        if (!whole) os << ')';
    };
    // Checks spreading more terms (variables and array elements, not bits) take more work,
    // about the square of their number, of the terms sampled and of the groups of sums
    const uint64_t nterms = std::min<uint64_t>(terms.size() + sumTerms, diversityMaxTerms);
    const uint64_t checkLimit = endp ? diversityLayerCheckWork : spreadCheckLimit(nterms);
    const VlSolverLimit limit{sess, checkLimit};
    const uint64_t workBefore = endp ? solverWork(sess) : 0;
    std::string keep;  // Surviving literals
    int lits = 0;  // Literals declared so far
    // A solve leaving uniqueness groups to be checked lazily keeps its values when the first
    // check fails, which then has the groups' elements mostly equal, and take their whole
    // 'distinct' rather than spread values they discard (see refineUnique)
    int checksLeft = m_uniqueLazy ? 1 : endp ? diversityLayerChecks : diversityMaxChecks;
    // Satisfied checks are the slow ones on large problems; past their limit, no further
    // check is made and the literals kept so far are the result
    int satisfiedLeft = diversityMaxSatisfied;
    const auto satisfied = [&]() {
        if (--satisfiedLeft <= 0) checksLeft = 0;
    };
    bool settled = true;  // The last check was satisfied, so its model satisfies keep
    std::vector<bool> dropped;
    // A whole scalar is tied first to a value its range constraints allow, if they narrow it
    std::unordered_map<const void*, FastTarget> targets;
    const bool large = terms.size() > diversityLargeTerms;
    // Of the selector of each chain of guards (see spread_guard), its value drawn first, by
    // the share of the solutions of each branch, whatever the number of terms: the part of a
    // space too large for UniGen2 holding a chain is spread however few they are (see unigen2)
    std::unordered_map<const void*, QData> tiedGuards;
    // Of each row chain (see spread_row_guard), its selector tied and the targets of its row
    RowTies rowTies;
    if (!m_spreadGuards.empty() || !m_rowGuards.empty()) {
        // The constraints of the branches drawn hold together, so each one's targets are tied
        std::unordered_map<const void*, FastTarget> unguarded;
        fastTargets(unguarded, true, nullptr);
        if (!m_spreadGuards.empty()) {
            drawGuards(rngr, terms, unguarded, tiedGuards);
            const std::vector<bool> active = activeGuards(tiedGuards);
            fastTargets(targets, true, &active);
            // The variables the picks of dists of the branches taken hold are not tied
            std::unordered_set<const void*> held;
            for (const FastConstraint& constraint : m_spreadConstraints) {
                if (constraint.held && constraint.guard >= 0
                    && static_cast<size_t>(constraint.guard) < active.size()
                    && active[constraint.guard]) {
                    held.insert(constraint.datap);
                }
            }
            if (!held.empty()) {
                terms.erase(std::remove_if(terms.begin(), terms.end(),
                                           [&](const PinTerm& term) {
                                               return held.count(term.varp->VlRandomVar::datap(0));
                                           }),
                            terms.end());
            }
        } else {
            targets = unguarded;
        }
        if (!m_rowGuards.empty()) drawRowGuards(rngr, terms, unguarded, rowTies);
    } else {
        fastTargets(targets, large || endp, nullptr);
    }
    // A size a solve keeping sizes leaves free, to a value of its range, see boundSizes
    for (const auto& sizeRange : m_sizeRanges) {
        // A size boundSizes found is a registered variable
        const auto it = m_vars.find(sizeRange.first);
        if (VL_UNCOVERABLE(it == m_vars.end())) {
            // LCOV_EXCL_START
            VL_FATAL_MT(__FILE__, __LINE__, "randomize", "Internal: size not registered");
            continue;
            // LCOV_EXCL_STOP
        }
        FastTarget target{{sizeRange.second}, it->second->width(), false, 0};
        target.count = rangesCount(target.ranges);
        const auto pair = targets.emplace(it->second->datap(0), target);
        if (!pair.second) pair.first->second = target;
    }
    // An enum variable, and each element of an array of enums, to one of the enum's values
    // (IEEE 1800-2023 18.3); a target fastTargets found stays, as the domain of a constrained
    // enum is among its constraints (see FastConstraintBuilder)
    if (!m_enumRanges.empty()) {
        for (const auto& namedVar : m_vars) {
            const auto rangesIt = m_enumRanges.find(namedVar.first);
            if (rangesIt == m_enumRanges.end()) continue;
            const VlRandomVar& var = *namedVar.second;
            targets.emplace(var.VlRandomVar::datap(0),
                            FastTarget{FastSharedRanges{rangesIt->second}, var.width(), false,
                                       rangesCount(rangesIt->second)});
        }
    }
    // The terms of each row chain's selector and targets; a selector's tie dropped drops
    // them all, its chain then in droppedRows, and they are tied as others are
    std::unordered_set<int> droppedRows;
    if (!rowTies.selectors.empty()) markRowTerms(terms, rowTies);
    bool chunked = false;  // The terms not kept are tied again in chunks, see pending
    std::vector<PinTerm> pending;  // Terms to tie in chunks, the next last
    while ((!terms.empty() || !pending.empty() || !sumGroups.empty()) && checksLeft > 0) {
        if (terms.empty() && pending.empty()) {
            // The groups of sums, from the model of the last check, if that held
            if (!settled) break;
            if (!sumTargets(rngr, sess, sumGroups, terms)) {
                m_spreadFailed = true;
                return false;
            }
            sumGroups.clear();
        }
        // The next chunk, after the parts split from the last one's conflicting terms
        while (terms.size() < diversityChunkTerms && !pending.empty()) {
            terms.push_back(pending.back());
            pending.pop_back();
        }
        for (size_t k = 0; k < terms.size(); ++k) {
            PinTerm& term = terms[k];
            os << "(declare-fun __Va" << lits + k << " () Bool)\n";
            os << "(assert (= __Va" << lits + k << " (=";
            emitTerm(term);
            os << " #b";
            // The elements of an array share its targets
            const void* basep
                = term.varp->dimension() ? term.varp->VlRandomVar::datap(0) : term.varp->datap(0);
            if (endp && !basep) {
                // An element ordered, a term of its own
                const auto arrayIt = m_solveBeforeArrays.find(term.varp->name());
                if (arrayIt != m_solveBeforeArrays.end()) {
                    basep = arrayIt->second->VlRandomVar::datap(0);
                }
            }
            const auto targetIt = term.lsb ? targets.end() : targets.find(basep);
            const auto tiedIt = term.lsb || term.varp->dimension()
                                    ? tiedGuards.end()
                                    : tiedGuards.find(term.varp->datap(0));
            // Of a row chain not dropped, the selector's value, or its target's range
            const FastTarget* rowTargetp = nullptr;
            const QData* rowValuep = nullptr;
            ElemKey key;
            if (term.row >= 0 && !droppedRows.count(term.row) && termElement(term, key)) {
                const auto selIt = rowTies.selectors.find(key);
                const auto rowTargetIt = rowTies.targets.find(key);
                if (term.rowSelector && selIt != rowTies.selectors.end()) {
                    rowValuep = &selIt->second.value;
                } else if (rowTargetIt != rowTies.targets.end()) {
                    rowTargetp = &rowTargetIt->second.target;
                }
            }
            if (term.targeted) {
                for (int b = term.width - 1; b >= 0; --b) {
                    os << ((term.target >> b) & 1 ? '1' : '0');
                }
                term.value0 = (term.target >> (term.width - 1)) & 1;
            } else if (rowValuep) {
                const QData value = *rowValuep;
                for (int b = term.width - 1; b >= 0; --b) os << ((value >> b) & 1 ? '1' : '0');
                term.value0 = (value >> (term.width - 1)) & 1;
            } else if (rowTargetp && rowTargetp->count) {
                const QData value = fastTargetValue(rngr, *rowTargetp);
                for (int b = term.width - 1; b >= 0; --b) os << ((value >> b) & 1 ? '1' : '0');
                term.value0 = (value >> (term.width - 1)) & 1;
            } else if (tiedIt != tiedGuards.end() && term.width == term.varp->width()) {
                const QData value = tiedIt->second;
                for (int b = term.width - 1; b >= 0; --b) os << ((value >> b) & 1 ? '1' : '0');
                term.value0 = (value >> (term.width - 1)) & 1;
            } else if (const TotalDraw* const drawp = sumTotalOf(totals, term)) {
                // Within its own ranges too, if any
                const bool own = targetIt != targets.end() && targetIt->second.width == term.width
                                 && !targetIt->second.isSigned;
                const QData value
                    = drawTotal(rngr, *drawp, term.width, own ? &targetIt->second : nullptr);
                for (int b = term.width - 1; b >= 0; --b) os << ((value >> b) & 1 ? '1' : '0');
                term.value0 = (value >> (term.width - 1)) & 1;
            } else if (targetIt != targets.end() && targetIt->second.width == term.width) {
                const QData value = fastTargetValue(rngr, targetIt->second);
                for (int b = term.width - 1; b >= 0; --b) os << ((value >> b) & 1 ? '1' : '0');
                term.value0 = (value >> (term.width - 1)) & 1;
            } else {
                IData bits = 0;
                for (int b = 0; b < term.width; ++b) {
                    if (!(b & VL_SIZEBITS_I)) bits = VL_RANDOM_RNG_I(rngr);
                    os << (VL_BITISSET_I(bits, b & VL_SIZEBITS_I) ? '1' : '0');
                }
                term.value0 = VL_BITISSET_I(bits, (term.width - 1) & VL_SIZEBITS_I) ? 1 : 0;
            }
            os << ")))\n";
        }
        std::vector<int> slotIds;
        // The first round of many terms, before chunks, takes diversityChunkAfter checks at
        // most
        const bool firstLarge = large && !chunked && !lits;
        int roundChecks = firstLarge ? std::min(checksLeft, diversityChunkAfter) : checksLeft;
        const int roundStart = roundChecks;
        settled = assumeDropping(rngr, sess, keep, lits, terms, dropped, roundChecks, nullptr,
                                 &slotIds, &satisfiedLeft,
                                 rowTies.selectors.empty() ? nullptr : &droppedRows);
        checksLeft -= roundStart - roundChecks;
        if (!settled && firstLarge && roundChecks <= 0 && checksLeft > 0) {
            // Out of the round's checks: the terms are tied again in chunks, in a random
            // order, those dropped last, as they conflict
            chunked = true;
            settled = false;  // The last check was not satisfied
            std::vector<PinTerm> conflicting;
            for (size_t k = 0; k < terms.size(); ++k) {
                (dropped[k] ? conflicting : pending).push_back(terms[k]);
            }
            for (size_t i = pending.size(); i > 1; --i) {
                std::swap(pending[i - 1], pending[VL_RANDOM_RNG_I(rngr) % i]);
            }
            pending.insert(pending.begin(), conflicting.begin(), conflicting.end());
            lits += terms.size();
            terms.clear();
            continue;
        }
        if (!settled) break;
        satisfied();
        std::vector<PinTerm> conflicted;
        std::vector<std::vector<PinTerm>> slots;  // Parts dropped for a whole array, per part
        for (size_t k = 0; k < terms.size(); ++k) {
            const PinTerm& term = terms[k];
            if (!dropped[k]) {
                keep += " __Va" + std::to_string(lits + k);
            } else if (term.width > 1 && slotIds[k] >= 0) {
                if (slots.size() <= static_cast<size_t>(slotIds[k])) slots.resize(slotIds[k] + 1);
                slots[slotIds[k]].push_back(term);
            } else if (term.width > 1) {
                conflicted.push_back(term);
            }
        }
        lits += terms.size();
        terms.clear();
        // Of a part dropped for a whole array, only a few elements spread over it are
        // checked below, and the others follow them: checking all would need a model
        // changing all of them, which is slow on a large array
        const size_t nalone = conflicted.size();
        std::vector<size_t> nsamples;  // Per slot
        for (const std::vector<PinTerm>& members : slots) {
            nsamples.push_back(std::min<size_t>(diversitySlotSamples, members.size()));
            for (size_t i = 0; i < nsamples.back(); ++i) {
                conflicted.push_back(members[diversitySample(i, members.size())]);
            }
        }
        if (endp && solverWork(sess) - workBefore > diversityLayerWork) checksLeft = 0;
        // Out of checks, the last model, which satisfies keep, is the result
        if (checksLeft <= 0) break;
        if (conflicted.empty()) {
            // Else the groups of sums are tied next, from that model
            if (sumGroups.empty()) break;
            pending.clear();
            continue;
        }
        // Which conflicted terms can differ from the last model's values at all
        os << "(get-value (";
        for (const PinTerm& term : conflicted) emitTerm(term);
        os << "))\n";
        std::vector<std::string> values;
        if (!readValues(sess, conflicted, values)) {
            m_spreadFailed = true;
            return false;
        }
        for (size_t k = 0; k < conflicted.size(); ++k) {
            os << "(declare-fun __Va" << lits + k << " () Bool)\n";
            os << "(assert (= __Va" << lits + k << " (not (=";
            emitTerm(conflicted[k]);
            os << ' ' << values[k] << "))))\n";
        }
        std::vector<bool> guessed;
        settled
            = assumeDropping(rngr, sess, keep, lits, conflicted, dropped, checksLeft, &guessed);
        if (!settled) break;
        satisfied();
        // A term dropped as a guess may still change on its own, which would leave its
        // bits unspread, so check it alone
        for (size_t k = 0; k < conflicted.size() && checksLeft > 0; ++k) {
            if (!guessed[k]) continue;
            os << "(check-sat-assuming (" << keep << " __Va" << lits + k << "))\n";
            --checksLeft;
            const VlSolverStatus status = sess.readStatus();
            settled = status == VlSolverStatus::SAT;
            if (settled) {
                dropped[k] = false;
                satisfied();
            }
            if (!settled && status != VlSolverStatus::UNSAT) {
                checksLeft = 0;  // Cut short or failed: no further check
                break;
            }
        }
        lits += conflicted.size();
        std::map<int, std::vector<size_t>> changeable;  // Parts able to change, per element
        for (size_t k = 0; k < conflicted.size(); ++k) {
            if (!dropped[k]) changeable[conflicted[k].root].push_back(k);
        }
        std::set<int> stopped;  // Elements that are one of a few constants
        for (const auto& it : changeable) {
            const std::vector<size_t>& parts = it.second;
            if (checksLeft <= 0) break;
            if (conflicted[parts[0]].width <= diversityWideBits || parts.size() < 2) continue;
            std::string assumed = keep;
            for (size_t i = 0; i < parts.size(); ++i, ++lits) {
                os << "(declare-fun __Va" << lits << " () Bool)\n";
                os << "(assert (= __Va" << lits << (i ? " (=" : " (not (=");
                emitTerm(conflicted[parts[i]]);
                os << ' ' << values[parts[i]] << (i ? ")))\n" : "))))\n");
                assumed += " __Va" + std::to_string(lits);
            }
            os << "(check-sat-assuming (" << assumed << "))\n";
            --checksLeft;
            const VlSolverStatus status = sess.readStatus();
            settled = status == VlSolverStatus::SAT;
            if (settled) {
                satisfied();
            } else if (status == VlSolverStatus::UNSAT) {
                stopped.insert(it.first);
            } else {
                checksLeft = 0;  // Cut short or failed: no further check
                break;
            }
        }
        const auto split = [&](const PinTerm& term) {
            const int step = (term.width + 1) / 2;
            for (int lsb = 0; lsb < term.width; lsb += step) {
                const int width = std::min(step, term.width - lsb);
                terms.push_back({term.varp, term.elem, term.lsb + lsb, width, term.root});
            }
        };
        const auto splitting
            = [&](size_t k) { return !dropped[k] && !stopped.count(conflicted[k].root); };
        for (size_t k = 0; k < nalone; ++k) {
            if (splitting(k)) split(conflicted[k]);
        }
        size_t samplek = nalone;
        for (size_t sloti = 0; sloti < slots.size(); ++sloti) {
            bool any = false;
            for (size_t i = 0; i < nsamples[sloti]; ++i) any |= splitting(samplek++);
            if (!any) continue;
            for (const PinTerm& term : slots[sloti]) split(term);
        }
    }
    if (endp) {
        *endp = checksLeft <= 0 || sess.cut() ? SpreadEnd::RAN_OUT
                : settled                     ? SpreadEnd::ENDED
                                              : SpreadEnd::UNSETTLED;
    }
    if (!settled) {
        // Out of checks, or a check failed or was cut short. With none kept, that is solving
        // the constraints again, which can cost many times the first check: after
        // assumptions, a solver such as z3 checks incrementally. So the session is checked
        // again once first, its answer taken only if not unknown: z3 answers unknown after a
        // check cut short only to the checks of a scope pushed under the limit, and at the
        // level the spreading's assumptions leave, a satisfied answer is a model. Past the
        // spreading limit, a fresh session finds it again instead, with the softs and dist
        // picks kept, under the spreading's limit if there are any, so constraints slow to
        // solve again cost no more than the check cut short.
        if (keep.empty() && uniqueExprsp) {
            os << "(check-sat-assuming ())\n";
            const VlSolverStatus status = sess.readStatus(true);
            if (status != VlSolverStatus::UNKNOWN) return status == VlSolverStatus::SAT;
            // Which writes its model
            const bool plain = m_softConstraints.empty() && m_distPicks.empty();
            resolveFresh(rngr, sess, *uniqueExprsp, plain ? freshLimit(nterms) : checkLimit);
            return false;
        }
        // With none kept, or after a check cut short, the values written before the spreading
        // stand: solving again would find no more random ones, and can take longer than any
        // check cut short. Else the kept literals are checked again under the same limit,
        // which the last satisfied check held them in, with others; if cut short too, the
        // values written stand as well.
        if (keep.empty() || sess.cut()) return false;
        os << "(check-sat-assuming (" << keep << "))\n";
        return sess.readStatus() == VlSolverStatus::SAT;
    }
    return true;
}

// The first index of element j of the array var, as registered (see ArrayInfo)
static int64_t firstIndex(const VlRandomVar& var, int j) {
    const auto it = var.m_arrVarsRefp->find({var.name(), j});
    // Callers take j from elementCount(), which counts these same keys
    if (VL_UNCOVERABLE(it == var.m_arrVarsRefp->end())) {
        // LCOV_EXCL_START
        VL_FATAL_MT(__FILE__, __LINE__, "randomize", "indexed_name not found in m_arr_vars");
        return -1;
        // LCOV_EXCL_STOP
    }
    return it->second->m_indices[0];
}

void VlRandomizerState::takeSumGroups(std::vector<PinTerm>& termsr,
                                      std::vector<SumGroup>& groupsr) const {
    // Of each array, the hint of a sum of all its elements, else of each of its rows by its
    // first index, found once
    struct Summed final {
        const SumHint* wholep = nullptr;
        std::unordered_map<int64_t, const SumHint*> rows;
    };
    std::unordered_map<const VlRandomVar*, Summed> summeds;
    // Of each hint, its group, the groups in the order of their first terms
    std::unordered_map<const SumHint*, size_t> groupIndices;
    std::vector<PinTerm> others;
    for (const PinTerm& term : termsr) {
        // Sums of at most 32 bits a part
        if (term.lsb || term.width != term.varp->width() || term.width > VL_IDATASIZE
            || !term.varp->isArray()) {
            others.push_back(term);
            continue;
        }
        const auto pair = summeds.emplace(term.varp, Summed{});
        Summed& summed = pair.first->second;
        if (pair.second) {
            const std::string name = term.varp->name();
            for (auto it = m_spreadSums.lower_bound({name, -1});
                 it != m_spreadSums.end() && it->first.first == name; ++it) {
                if (it->first.second < 0) {
                    summed.wholep = &it->second;
                } else {
                    summed.rows.emplace(it->first.second, &it->second);
                }
            }
        }
        const SumHint* hintp = summed.wholep;
        if (!hintp && !summed.rows.empty()) {
            const auto rowIt = summed.rows.find(firstIndex(*term.varp, term.elem));
            if (rowIt != summed.rows.end()) hintp = rowIt->second;
        }
        if (!hintp) {
            others.push_back(term);
            continue;
        }
        const auto groupPair = groupIndices.emplace(hintp, groupsr.size());
        if (groupPair.second) groupsr.push_back(SumGroup{hintp, {}});
        groupsr[groupPair.first->second].terms.push_back(term);
    }
    termsr.swap(others);
}

bool VlRandomizerState::sumWraps(const FastRanges& ranges, bool isSigned, int width, size_t count,
                                 const SumHint& hint) {
    // The largest value of 'bits' bits
    const auto most = [](int bits) { return bits >= 64 ? ~QData{0} : (QData{1} << bits) - 1; };
    const QData parts = count;
    if (!isSigned) {
        // Of values of at most 32 bits, fewer than 2^31, so not wrapping 64 bits
        return parts * ranges.back().hi > most(hint.isSigned ? hint.width - 1 : hint.width);
    }
    const int64_t bias = int64_t{1} << (width - 1);
    const int64_t least
        = static_cast<int64_t>(parts) * (static_cast<int64_t>(ranges.front().lo) - bias);
    const int64_t largest
        = static_cast<int64_t>(parts) * (static_cast<int64_t>(ranges.back().hi) - bias);
    if (!hint.isSigned) return least < 0 || static_cast<QData>(largest) > most(hint.width);
    const int64_t limit = static_cast<int64_t>(most(hint.width - 1));
    return least < -limit - 1 || largest > limit;
}

void VlRandomizerState::sumTotals(
    const std::vector<SumGroup>& groups,
    std::unordered_map<VarRowKey, TotalDraw, VarRowKeyHash>& totalsr) const {
    std::unordered_map<const void*, FastTarget> targets;
    fastTargets(targets, true, nullptr);
    for (const SumGroup& group : groups) {
        if (group.hintp->total.first.empty()) continue;
        const PinTerm& first = group.terms.front();
        const auto targetIt = targets.find(first.varp->VlRandomVar::datap(0));
        FastTarget elems{{FastRange{0, VL_MASK_Q(first.width), 1, 1}}, first.width, false, 0};
        if (targetIt != targets.end() && targetIt->second.width == first.width) {
            elems = targetIt->second;
        }
        if (elems.isSigned
            || sumWraps(elems.ranges, false, first.width, group.terms.size(), *group.hintp)) {
            continue;
        }
        elems.count = rangesCount(elems.ranges);
        const QData parts = group.terms.size();
        const TotalDraw made{group.terms.size(), elems, parts * elems.ranges.front().lo,
                             parts * elems.ranges.back().hi};
        // The compiler names a rand variable of the class, which registration declares
        const auto varIt = m_vars.find(group.hintp->total.first);
        if (VL_UNCOVERABLE(varIt == m_vars.end())) {
            // LCOV_EXCL_START
            VL_FATAL_MT(__FILE__, __LINE__, "randomize",
                        "Internal: total of a sum not registered");
            continue;
            // LCOV_EXCL_STOP
        }
        const auto pair
            = totalsr.emplace(VarRowKey{varIt->second.get(), group.hintp->total.second}, made);
        if (!pair.second) {
            TotalDraw& drawr = pair.first->second;
            drawr.lo = std::max(drawr.lo, made.lo);
            drawr.hi = std::min(drawr.hi, made.hi);
        }
    }
}

const VlRandomizerState::TotalDraw* VlRandomizerState::sumTotalOf(
    const std::unordered_map<VarRowKey, TotalDraw, VarRowKeyHash>& totals, const PinTerm& term) {
    if (totals.empty() || term.lsb || term.width != term.varp->width()) return nullptr;
    auto it = totals.find({term.varp, -1});
    if (it == totals.end() && term.varp->isArray()) {
        it = totals.find({term.varp, firstIndex(*term.varp, term.elem)});
    }
    return it == totals.end() ? nullptr : &it->second;
}

QData VlRandomizerState::drawTotal(VlRNG& rngr, const TotalDraw& draw, int width,
                                   const FastTarget* ownp) {
    static constexpr int totalTrials = 16;
    for (int trial = 0; trial < totalTrials; ++trial) {
        QData value = 0;
        for (size_t i = 0; i < draw.count; ++i) value += fastTargetValue(rngr, draw.elems);
        if (value >= draw.lo && value <= draw.hi && (!ownp || inRanges(ownp->ranges, value))) {
            return value;
        }
    }
    FastTarget total{{FastRange{draw.lo, draw.hi, 1, 1}}, width, false, 0};
    if (ownp) total.ranges = FastSharedRanges{fastIntersect(total.ranges, ownp->ranges)};
    total.count = rangesCount(total.ranges);
    return fastTargetValue(rngr, total);
}

bool VlRandomizerState::inRanges(const FastRanges& ranges, QData value) {
    const auto it = std::upper_bound(ranges.begin(), ranges.end(), value,
                                     [](QData v, const FastRange& range) { return v < range.lo; });
    return it != ranges.begin() && value <= std::prev(it)->hi;
}

void VlRandomizerState::drawCompositionExact(VlRNG& rngr, const FastRanges& ranges, size_t count,
                                             QData excess, std::vector<QData>& partsr) {
    const QData lo = ranges.front().lo;
    const size_t width = excess + 1;
    // Of each number of parts, the ways of making up each excess, scaled by the largest of
    // them, as they overflow a double: the draws below compare the ways of one count only
    std::vector<double> ways((count + 1) * width, 0.0);
    ways[0] = 1.0;
    std::vector<double> prefix(width + 1);  // Of the ways of one count, sums of the first ones
    for (size_t k = 1; k <= count; ++k) {
        const double* const fewerp = &ways[(k - 1) * width];
        for (size_t s = 0; s < width; ++s) prefix[s + 1] = prefix[s] + fewerp[s];
        double* const waysp = &ways[k * width];
        double most = 0.0;
        for (size_t s = 0; s < width; ++s) {
            for (const FastRange& range : ranges) {
                if (range.lo - lo > s) break;
                const QData last = std::min<QData>(range.hi - lo, s);
                waysp[s] += prefix[s - (range.lo - lo) + 1] - prefix[s - last];
            }
            most = std::max(most, waysp[s]);
        }
        for (size_t s = 0; s < width; ++s) waysp[s] /= most;
    }
    // Each part, the last first, as likely as the ways the others make up what it leaves
    QData left = excess;
    for (size_t k = count; k > 0; --k) {
        const double* const fewerp = &ways[(k - 1) * width];
        double total = 0.0;
        for (const FastRange& range : ranges) {
            for (QData part = range.lo - lo; part <= range.hi - lo && part <= left; ++part) {
                total += fewerp[left - part];
            }
        }
        static constexpr QData drawUnits = QData{1} << 53;
        double pick = total * (static_cast<double>(vl_fastBelow(rngr, drawUnits)) + 0.5)
                      / static_cast<double>(drawUnits);
        QData chosen = 0;
        for (const FastRange& range : ranges) {
            for (QData part = range.lo - lo; part <= range.hi - lo && part <= left && pick > 0.0;
                 ++part) {
                if (fewerp[left - part] == 0.0) continue;
                chosen = part;
                pick -= fewerp[left - part];
            }
        }
        partsr[k - 1] = chosen;
        left -= chosen;
    }
}

bool VlRandomizerState::drawComposition(VlRNG& rngr, const FastRanges& ranges, size_t count,
                                        QData total, std::vector<QData>& partsr) {
    static constexpr int compositionTrials = 16;
    const QData lo = ranges.front().lo;
    const QData hi = ranges.back().hi;
    const QData span = hi - lo;
    // A total no values make up, as the ranges are targets of spreading the model need not
    // obey, is drawn of none
    if (total < count * lo || total - count * lo > count * span) return false;
    // An excess over the least past half the most is drawn as its complement, of the values
    // reflected: the ways of making up an excess past the likeliest, of the exact draw, lose
    // their precision, and stars and bars draw the complement far more likely within span
    const bool complement = total - count * lo > count * span / 2;
    FastRanges reflected;
    if (complement) {
        for (auto it = ranges.rbegin(); it != ranges.rend(); ++it) {
            reflected.push_back(
                FastRange{lo + hi - it->hi, lo + hi - it->lo, it->weight, it->scale});
        }
    }
    const FastRanges& drawn = complement ? reflected : ranges;
    const QData excess = complement ? count * span - (total - count * lo) : total - count * lo;
    partsr.assign(count, 0);
    const auto fits = [&]() {
        for (const QData part : partsr) {
            if (part > span || !inRanges(drawn, lo + part)) return false;
        }
        return true;
    };
    if (count * (excess + 1) <= compositionMaxCells) {
        drawCompositionExact(rngr, drawn, count, excess, partsr);
    } else {
        // The k - 1 bars among excess + k - 1 places, those of the stars the others
        const QData places = excess + count - 1;
        std::vector<QData> bars;
        bool fit = false;
        for (int trial = 0; trial < compositionTrials && !fit; ++trial) {
            bars.clear();
            if (places < compositionShuffleParts * count) {
                // Few places: the first of them shuffled
                for (QData i = 0; i < places; ++i) bars.push_back(i);
                for (size_t i = 0; i + 1 < count; ++i) {
                    std::swap(bars[i], bars[i + vl_fastBelow(rngr, places - i)]);
                }
                bars.resize(count - 1);
            } else {
                std::unordered_set<QData> taken;
                while (bars.size() + 1 < count) {
                    const QData bar = vl_fastBelow(rngr, places);
                    if (taken.insert(bar).second) bars.push_back(bar);
                }
            }
            std::sort(bars.begin(), bars.end());
            QData last = 0;  // Places before the next part
            for (size_t i = 0; i < count; ++i) {
                const QData end = i + 1 < count ? bars[i] : places;
                partsr[i] = end - last;
                last = end + 1;
            }
            fit = fits();
        }
        if (!fit) {
            // Each part in turn, in a random order, within span of what the others can make up
            std::vector<size_t> order(count);
            for (size_t i = 0; i < count; ++i) order[i] = i;
            for (size_t i = count; i > 1; --i) {
                std::swap(order[i - 1], order[vl_fastBelow(rngr, i)]);
            }
            QData left = excess;
            for (size_t i = 0; i + 1 < count; ++i) {
                const QData rest = (count - 1 - i) * span;
                const QData least = left > rest ? left - rest : 0;
                const QData most = std::min(span, left);
                partsr[order[i]] = least + vl_fastBelow(rngr, most - least + 1);
                left -= partsr[order[i]];
            }
            partsr[order[count - 1]] = left;
        }
    }
    if (complement) {
        for (QData& part : partsr) part = span - part;
    }
    // Parts making up the total within the ranges, else none
    QData sum = 0;
    for (const QData part : partsr) {
        if (part > span || !inRanges(ranges, lo + part)) return false;
        sum += part;
    }
    return sum == total - count * lo;
}

bool VlRandomizerState::sumTargets(VlRNG& rngr, VlSolverSession& sess,
                                   const std::vector<SumGroup>& groups,
                                   std::vector<PinTerm>& termsr) VL_REQUIRES(sess.m_mutex) {
    std::vector<PinTerm> all;
    for (const SumGroup& group : groups) {
        all.insert(all.end(), group.terms.begin(), group.terms.end());
    }
    std::iostream& os = sess.os();
    os << "(get-value (";
    for (const PinTerm& term : all) term.varp->emitElement(os, term.elem);
    os << "))\n";
    std::vector<std::string> values;
    if (!readValues(sess, all, values)) return false;
    // The ranges of the elements of each array, of however few terms
    std::unordered_map<const void*, FastTarget> targets;
    fastTargets(targets, true, nullptr);
    size_t k = 0;
    std::vector<QData> parts;
    for (const SumGroup& sumGroup : groups) {
        const std::vector<PinTerm>& group = sumGroup.terms;
        const PinTerm& first = group.front();
        const int width = first.width;
        // In the constraints' ordered coordinates, else every value
        const auto targetIt = targets.find(first.varp->VlRandomVar::datap(0));
        const bool ranged = targetIt != targets.end() && targetIt->second.width == width;
        const bool isSigned = ranged && targetIt->second.isSigned;
        const FastRanges whole{{0, VL_MASK_Q(width), 1, 1}};
        const FastRanges& ranges = ranged ? targetIt->second.ranges.get() : whole;
        const QData flip = isSigned ? QData{1} << (width - 1) : 0;
        QData total = 0;
        bool read = true;
        for (size_t i = 0; i < group.size(); ++i) {
            std::string bits;
            read &= smtLiteralBits(values[k + i], width, bits);
            QData value = 0;
            for (const char c : bits) value = (value << 1) | (c == '1');
            total += value ^ flip;
        }
        // Of a sum that may wrap, the model's total is one of several the sum's value has
        const bool drawn = read && !ranges.empty()
                           && !sumWraps(ranges, isSigned, width, group.size(), *sumGroup.hintp)
                           && drawComposition(rngr, ranges, group.size(), total, parts);
        for (size_t i = 0; i < group.size(); ++i) {
            termsr.push_back(group[i]);
            if (!drawn) continue;
            termsr.back().targeted = true;
            termsr.back().target = (ranges.front().lo + parts[i]) ^ flip;
        }
        k += group.size();
    }
    return true;
}

bool VlRandomizerState::drawWeightedComposition(VlRNG& rngr,
                                                const std::vector<ValueWeights>& weights,
                                                QData total, std::vector<QData>& valuesr) {
    static constexpr QData drawUnits = QData{1} << 53;
    // A uniform fraction of below one
    const auto fraction
        = [&]() { return static_cast<double>(vl_fastBelow(rngr, drawUnits)) / drawUnits; };
    const size_t count = weights.size();
    valuesr.assign(count, 0);
    if (vl_compositionExact(count, total)) {
        // Exactly: of the first k elements, the logarithm of the weight of all their values
        // making up each sum, as the weights of sums far from the likeliest would underflow;
        // then backwards each element's value by its weight times that of the elements before
        // it making up the rest
        const double none = -std::numeric_limits<double>::infinity();
        // The logarithm of the sum of the values of two logarithms
        const auto logAdd = [&](double a, double b) {
            if (a < b) std::swap(a, b);
            return b == none ? a : a + std::log1p(std::exp(b - a));
        };
        const size_t sums = static_cast<size_t>(total) + 1;
        std::vector<double> rows((count + 1) * sums, none);
        rows[0] = 0;
        std::vector<double> pre(sums);  // Of the row before, sums within blocks to each sum
        std::vector<double> suf(sums);  // And from each sum
        for (size_t k = 1; k <= count; ++k) {
            const double* const lastp = &rows[(k - 1) * sums];
            double* const rowp = &rows[k * sums];
            for (const ValuePiece& piece : weights[k - 1].pieces) {
                if (piece.first > total) continue;
                // The sums of the row before over windows of the piece's values, each of a
                // block of its count, or of the ends of two
                const size_t len = static_cast<size_t>(std::min<QData>(piece.count, sums));
                for (size_t j = 0; j < sums; ++j) {
                    pre[j] = (j % len) != 0 ? logAdd(lastp[j], pre[j - 1]) : lastp[j];
                }
                for (size_t j = sums; j-- > 0;) {
                    suf[j] = (j + 1) % len != 0 && j + 1 < sums ? logAdd(lastp[j], suf[j + 1])
                                                                : lastp[j];
                }
                const double weight = std::log(piece.weight);
                for (size_t sum = static_cast<size_t>(piece.first); sum < sums; ++sum) {
                    const size_t last = sum - static_cast<size_t>(piece.first);
                    double window;
                    if (last + 1 < len) {
                        window = pre[last];
                    } else {
                        const size_t first = last + 1 - len;
                        window = (first % len) != 0 ? logAdd(suf[first], pre[last]) : suf[first];
                    }
                    if (window != none) rowp[sum] = logAdd(rowp[sum], weight + window);
                }
            }
        }
        if (rows[count * sums + total] == none) return false;
        QData left = total;
        for (size_t k = count; k > 0; --k) {
            const double* const lastp = &rows[(k - 1) * sums];
            const auto forEach = [&](const std::function<bool(QData, double)>& visit) {
                for (const ValuePiece& piece : weights[k - 1].pieces) {
                    const double weight = std::log(piece.weight);
                    for (QData value = piece.first;
                         value <= left && value - piece.first < piece.count; ++value) {
                        if (visit(value, weight + lastp[left - value])) return;
                    }
                }
            };
            // Of the odds, relative to the likeliest
            double most = none;
            forEach([&](QData, double odds) {
                most = std::max(most, odds);
                return false;
            });
            double mass = 0;
            forEach([&](QData, double odds) {
                mass += std::exp(odds - most);
                return false;
            });
            double pick = mass * fraction();
            QData chosen = left + 1;
            forEach([&](QData value, double odds) {
                const double share = std::exp(odds - most);
                if (share > 0) chosen = value;
                pick -= share;
                return share > 0 && pick < 0;
            });
            valuesr[k - 1] = chosen;
            left -= chosen;
        }
        return true;
    }
    // A value of w, by its weights
    const auto draw = [&](const ValueWeights& w) {
        double pick = w.total * fraction();
        for (const ValuePiece& piece : w.pieces) {
            const double mass = piece.weight * static_cast<double>(piece.count);
            if (pick < mass || &piece == &w.pieces.back()) {
                return piece.first + vl_fastBelow(rngr, piece.count);
            }
            pick -= mass;
        }
        return QData{0};  // LCOV_EXCL_LINE  // Pieces are never empty
    };
    QData sum = 0;
    for (size_t i = 0; i < count; ++i) {
        valuesr[i] = draw(weights[i]);
        sum += valuesr[i];
    }
    // Independent draws made to add up: in a random order, each part moved as far toward the
    // total as its values go
    std::vector<size_t> order(count);
    std::iota(order.begin(), order.end(), 0);
    for (int pass = 0; pass < compositionRepairPasses && sum != total; ++pass) {
        for (size_t i = count; i > 1; --i) std::swap(order[i - 1], order[vl_fastBelow(rngr, i)]);
        for (const size_t i : order) {
            if (sum == total) break;
            const QData value = valuesr[i];
            QData best = value;
            if (total > sum) {
                const QData want = value + (total - sum);
                for (const ValuePiece& piece : weights[i].pieces) {
                    if (piece.first <= want) {
                        best = std::max(best, std::min(want, piece.first + piece.count - 1));
                    }
                }
            } else {
                const QData want = sum - total > value ? 0 : value - (sum - total);
                for (const ValuePiece& piece : weights[i].pieces) {
                    if (piece.first + piece.count - 1 >= want) {
                        best = std::min(best, std::max(want, piece.first));
                    }
                }
            }
            sum = sum - value + best;
            valuesr[i] = best;
        }
    }
    if (sum != total) return false;
    // A chain of moves keeping the total, each between two parts, whose values are drawn
    // anew by the product of their weights among those keeping their sum (Gibbs sampling),
    // so the odds of the values tend to the product of all the weights
    if (count < 2) return true;
    std::vector<ValuePiece> spans;  // Of the first's values, where the odds are constant
    const uint64_t moves = compositionMovesPerPart * count;
    for (uint64_t move = 0; move < moves; ++move) {
        const size_t i = vl_fastBelow(rngr, count);
        size_t j = vl_fastBelow(rngr, count - 1);
        if (j >= i) ++j;
        const QData both = valuesr[i] + valuesr[j];
        spans.clear();
        double mass = 0;
        for (const ValuePiece& first : weights[i].pieces) {
            for (const ValuePiece& second : weights[j].pieces) {
                // The first's value, of first, leaving the second's in second
                const QData secondLast = second.first + second.count - 1;
                if (both < second.first) continue;
                const QData lo = std::max(first.first, both > secondLast ? both - secondLast : 0);
                const QData hi = std::min(first.first + first.count - 1, both - second.first);
                if (lo > hi) continue;
                spans.push_back({lo, hi - lo + 1, first.weight * second.weight});
                mass += spans.back().weight * static_cast<double>(spans.back().count);
            }
        }
        double pick = mass * fraction();
        for (const ValuePiece& span : spans) {
            const double spanMass = span.weight * static_cast<double>(span.count);
            if (pick < spanMass || &span == &spans.back()) {
                valuesr[i] = span.first + vl_fastBelow(rngr, span.count);
                valuesr[j] = both - valuesr[i];
                break;
            }
            pick -= spanMass;
        }
    }
    return true;
}

// The sum of two values of logarithms a and b, as a logarithm, of none 0
static double vl_logAdd(double a, double b) {
    if (a < b) std::swap(a, b);
    return std::isinf(b) && b < 0 ? a : a + std::log1p(std::exp(b - a));
}

// One of logs, the logarithms of the odds of each, drawn by its index; of logs at least one finite
static size_t vl_pickLog(VlRNG& rngr, const std::vector<double>& logs) {
    static constexpr QData drawUnits = QData{1} << 53;
    const double top = *std::max_element(logs.begin(), logs.end());
    double mass = 0;
    for (const double value : logs) mass += std::exp(value - top);
    double pick = mass * static_cast<double>(vl_fastBelow(rngr, drawUnits)) / drawUnits;
    // The last of odds above none takes what pick leaves, rounding aside
    size_t last = logs.size() - 1;
    while (std::isinf(logs[last])) --last;
    for (size_t i = 0; i < last; ++i) {
        pick -= std::exp(logs[i] - top);
        if (pick < 0) return i;
    }
    return last;
}

// Into runsr, the runs of weights, of count values totalling total, with how many values each
// may hold: false unless two, and the values make up total, and the ways of each are few
// enough to count (see gappedMaxCells, gappedMaxCellsPerValue)
bool VlRandomizerState::gappedRuns(const ValueWeights& weights, size_t count, QData total,
                                   std::vector<GappedRun>& runsr) {
    std::vector<ValuePiece> pieces = weights.pieces;
    std::sort(pieces.begin(), pieces.end(),
              [](const ValuePiece& a, const ValuePiece& b) { return a.first < b.first; });
    for (const ValuePiece& piece : pieces) {
        if (runsr.empty() || piece.first > runsr.back().lo + runsr.back().len) {
            runsr.emplace_back();
            runsr.back().lo = piece.first;
        }
        GappedRun& run = runsr.back();
        run.len = std::max(run.len, piece.first + piece.count - run.lo);
        run.excess.pieces.push_back({piece.first - run.lo, piece.count, piece.weight});
        run.excess.total += piece.weight * static_cast<double>(piece.count);
    }
    // Of two runs, whose ways together are of each number of values the first holds; of more,
    // of each way of sharing the values among them
    if (runsr.size() != 2) return false;
    // The values each run may hold: the others all at their least, or at their most
    const QData least = runsr.front().lo;
    const QData most = runsr.back().lo + runsr.back().len - 1;
    if (total < count * least || total > count * most) return false;
    const uint64_t maxCells = std::min<uint64_t>(gappedMaxCells, count * gappedMaxCellsPerValue);
    uint64_t cells = 0;
    for (GappedRun& run : runsr) {
        QData bound = count;
        if (run.lo > least) {
            bound = std::min<QData>(bound, (total - count * least) / (run.lo - least));
        }
        const QData high = run.lo + run.len - 1;
        if (high < most) bound = std::min<QData>(bound, (count * most - total) / (most - high));
        run.most = static_cast<size_t>(bound);
        // Counted without wrapping: the excesses of the most values, then all their rows
        const bool few = !run.most || run.len - 1 <= maxCells / run.most;
        const uint64_t rowCells
            = few ? (run.most * (run.len - 1) + 1) * run.excess.pieces.size() : 0;
        if (!few || rowCells > maxCells || run.most + 1 > (maxCells - cells) / rowCells) {
            VL_DEBUG_IF(VL_DBG_MSGF("- randomize: sum of %" PRIu64
                                    " values not drawn by runs, of more"
                                    " sums of ways than %" PRIu64 "\n",
                                    static_cast<uint64_t>(count), maxCells););
            return false;
        }
        cells += (run.most + 1) * rowCells;
    }
    return true;
}

// Into run.ways, the ways of the run, of one more value at a time, by its weights over windows
// of the ways before, as of drawWeightedComposition, by sums within blocks of a piece's count
void VlRandomizerState::gappedWays(GappedRun& run) {
    const double none = -std::numeric_limits<double>::infinity();
    std::vector<double> pre;
    std::vector<double> suf;
    run.ways.assign(run.most + 1, {});
    run.ways[0] = {0.0};
    for (size_t k = 1; k <= run.most; ++k) {
        std::vector<double> last = run.ways[k - 1];
        std::vector<double>& row = run.ways[k];
        row.assign(k * (run.len - 1) + 1, none);
        last.resize(row.size(), none);  // Of no ways past its end
        pre.resize(row.size());
        suf.resize(row.size());
        for (const ValuePiece& piece : run.excess.pieces) {
            const size_t len = static_cast<size_t>(std::min<QData>(piece.count, row.size()));
            for (size_t j = 0; j < row.size(); ++j) {
                pre[j] = (j % len) != 0 ? vl_logAdd(last[j], pre[j - 1]) : last[j];
            }
            for (size_t j = row.size(); j-- > 0;) {
                suf[j] = (j + 1) % len != 0 && j + 1 < row.size() ? vl_logAdd(last[j], suf[j + 1])
                                                                  : last[j];
            }
            const double weight = std::log(piece.weight);
            for (size_t e = static_cast<size_t>(piece.first); e < row.size(); ++e) {
                const size_t high = e - static_cast<size_t>(piece.first);
                double window;
                if (high + 1 < len) {
                    window = pre[high];
                } else {
                    const size_t low = high + 1 - len;
                    window = (low % len) != 0 ? vl_logAdd(suf[low], pre[high]) : suf[low];
                }
                if (window != none) row[e] = vl_logAdd(row[e], weight + window);
            }
        }
    }
}

// Into the values valuesr of run r, as runOf gives them, the held values of the run making up
// excess over its least, one at a time, each by its weight and the ways of the rest making up
// the excess left
void VlRandomizerState::drawRunValues(VlRNG& rngr, const GappedRun& run, size_t r, size_t held,
                                      QData excess, const std::vector<size_t>& runOf,
                                      std::vector<QData>& valuesr) {
    const double none = -std::numeric_limits<double>::infinity();
    size_t rest = held;
    std::vector<double> weightOf;
    std::vector<double> logs;
    for (size_t i = 0; i < runOf.size(); ++i) {
        if (runOf[i] != r) continue;
        --rest;
        const QData restMost = rest * (run.len - 1);
        const QData low = excess > restMost ? excess - restMost : 0;
        const QData high = std::min(excess, run.len - 1);
        weightOf.assign(high - low + 1, 0.0);
        for (const ValuePiece& piece : run.excess.pieces) {
            const QData from = std::max(piece.first, low);
            const QData to = std::min(piece.first + piece.count - 1, high);
            for (QData x = from; x <= to; ++x) weightOf[x - low] += piece.weight;
        }
        logs.clear();
        for (QData x = low; x <= high; ++x) {
            const double ways = run.ways[rest][excess - x];
            logs.push_back(
                weightOf[x - low] > 0 && ways != none ? std::log(weightOf[x - low]) + ways : none);
        }
        const QData x = low + vl_pickLog(rngr, logs);
        valuesr[i] = run.lo + x;
        excess -= x;
    }
}

bool VlRandomizerState::drawGappedComposition(VlRNG& rngr, const ValueWeights& weights,
                                              size_t count, QData total,
                                              std::vector<QData>& valuesr) {
    const double none = -std::numeric_limits<double>::infinity();
    std::vector<GappedRun> runs;
    if (!gappedRuns(weights, count, total, runs)) return false;
    for (GappedRun& run : runs) gappedWays(run);
    // How many values the first run holds and the excess of the two over their least, by the
    // weight of all the ways of making those up, the order of the values aside. Of each number
    // of values up to count, the logarithm of its factorial, in time linear in count
    // (std::lgamma would write the global signgam).
    std::vector<double> logFactorial(count + 1, 0.0);
    for (size_t i = 2; i <= count; ++i) {
        logFactorial[i] = logFactorial[i - 1] + std::log(static_cast<double>(i));
    }
    // Of the excess left, the logarithm of the weight of each split between the runs, of k values
    // of the first
    const auto splitWays = [&](size_t k, QData left, std::vector<std::pair<QData, double>>& out) {
        const std::vector<double>& first = runs[0].ways[k];
        const std::vector<double>& second = runs[1].ways[count - k];
        out.clear();
        for (QData e = left >= second.size() ? left - second.size() + 1 : 0;
             e < first.size() && e <= left; ++e) {
            if (first[e] != none && second[left - e] != none) {
                out.emplace_back(e, first[e] + second[left - e]);
            }
        }
    };
    std::vector<std::pair<QData, double>> splits;
    std::vector<size_t> ks;
    std::vector<double> logs;
    for (size_t k = count > runs[1].most ? count - runs[1].most : 0;
         k <= std::min(count, runs[0].most); ++k) {
        // Not below zero, as the second run holds at most its most values
        splitWays(k, total - k * runs[0].lo - (count - k) * runs[1].lo, splits);
        double weight = none;
        for (const auto& split : splits) weight = vl_logAdd(weight, split.second);
        if (weight == none) continue;
        ks.push_back(k);
        logs.push_back(weight + logFactorial[count] - logFactorial[k] - logFactorial[count - k]);
    }
    if (ks.empty()) return false;  // Of a sum within a gap, which nothing makes up
    const size_t k = ks[vl_pickLog(rngr, logs)];
    const QData left = total - k * runs[0].lo - (count - k) * runs[1].lo;
    splitWays(k, left, splits);
    logs.clear();
    for (const auto& split : splits) logs.push_back(split.second);
    const QData firstExcess = splits[vl_pickLog(rngr, logs)].first;
    const size_t held[2] = {k, count - k};
    // Which values are of which run, in a uniform order, as the weights are each value's
    std::vector<size_t> runOf;
    for (size_t r = 0; r < runs.size(); ++r) runOf.insert(runOf.end(), held[r], r);
    for (size_t i = runOf.size(); i > 1; --i) {
        std::swap(runOf[i - 1], runOf[vl_fastBelow(rngr, i)]);
    }
    valuesr.assign(count, 0);
    drawRunValues(rngr, runs[0], 0, held[0], firstExcess, runOf, valuesr);
    drawRunValues(rngr, runs[1], 1, held[1], left - firstExcess, runOf, valuesr);
    VL_DEBUG_IF(VL_DBG_MSGF("- randomize: sum of %" PRIu64 " values drawn by runs\n",
                            static_cast<uint64_t>(count)););
    return true;
}

size_t VlRandomizerState::prePinSums(VlRNG& rngr, VlSolverSession& sess, RelaxLift& lift,
                                     const std::function<void()>& rebuild, bool& heldr)
    VL_REQUIRES(sess.m_mutex) {
    // heldr: in, whether to read the model of a satisfied check; out, whether it was read
    const bool read = std::exchange(heldr, false);
    // The arrays of sums of constants, of their elements each a term
    std::set<std::string> names;
    for (const auto& pair : m_spreadSums) {
        if (pair.second.known && !pair.second.isSigned) names.insert(pair.first.first);
    }
    std::vector<PinTerm> terms;
    for (const std::string& name : names) {
        const auto varIt = m_vars.find(name);
        if (varIt == m_vars.end() || !varIt->second->isArray()) continue;
        const VlRandomVar* const varp = varIt->second.get();
        const int count = static_cast<int>(varp->countMatchingElements(m_arr_vars, name));
        for (int elem = 0; elem < count; ++elem) {
            terms.push_back(PinTerm{varp, elem, 0, varp->width(), 0});
        }
    }
    std::vector<SumGroup> groups;
    if (!terms.empty()) takeSumGroups(terms, groups);
    if (groups.empty()) return 0;
    // The dists drawn by their weights, by their targets
    std::unordered_map<std::string, const DistSite*> sites;
    for (const DistSite& site : m_dists) {
        if (distKept(site) && !site.buckets.empty()) sites.emplace(site.target, &site);
    }
    std::unordered_map<const void*, FastTarget> targets;
    fastTargets(targets, true, nullptr);
    // Of each group drawn, its elements' solver terms and values, and dists
    struct Drawn final {
        const SumGroup* groupp = nullptr;
        std::vector<std::string> names;
        std::vector<QData> values;
        std::vector<const DistSite*> sitesp;
    };
    std::vector<Drawn> drawns;
    for (const SumGroup& group : groups) {
        const SumHint& hint = *group.hintp;
        if (!hint.known) continue;
        const int width = group.terms.front().width;
        const auto targetIt = targets.find(group.terms.front().varp->VlRandomVar::datap(0));
        const FastTarget* const targetp
            = targetIt != targets.end() && targetIt->second.width == width
                      && !targetIt->second.isSigned && !targetIt->second.ranges.empty()
                  ? &targetIt->second
                  : nullptr;
        Drawn drawn{&group, {}, {}, {}};
        std::vector<ValueWeights> weights;
        bool usable = true;
        bool weighted = false;  // Of an element of a dist
        bool gapped = false;  // Of an element of runs of values apart, see below
        QData most = 0;  // The sum of the elements' most values
        for (const PinTerm& term : group.terms) {
            std::ostringstream termOs;
            term.varp->emitElement(termOs, term.elem);
            std::string termName = termOs.str();
            if (!termName.empty() && termName[0] == ' ') termName.erase(0, 1);
            ValueWeights w;
            const auto siteIt = sites.find(termName);
            const DistSite* const sitep = siteIt != sites.end() ? siteIt->second : nullptr;
            if (sitep) {
                if (sitep->soft || sitep->width != width) {
                    usable = false;
                    break;
                }
                weighted = true;
                // Of the element's width, at most 32, as takeSumGroups groups no wider term
                const QData values = QData{1} << width;
                for (const DistBucket& bucket : sitep->buckets) {
                    const auto toQ = [&](const DistWords& words) {
                        QData q = words.empty() ? 0 : words[0];
                        if (words.size() > 1) q |= static_cast<QData>(words[1]) << VL_EDATASIZE;
                        return q;
                    };
                    double bucketValues = 0;
                    for (const DistPiece& piece : bucket.pieces) {
                        bucketValues += static_cast<double>(std::min(toQ(piece.count), values));
                    }
                    const double perValue = static_cast<double>(toQ(bucket.mass)) / bucketValues;
                    for (const DistPiece& piece : bucket.pieces) {
                        const QData first = toQ(piece.first) & (values - 1);
                        const QData pieceCount = std::min(toQ(piece.count), values);
                        // Within the width: a sum equals a constant only of unsigned elements
                        // (see spread_sum), whose dist pieces do not wrap
                        if (VL_UNCOVERABLE(pieceCount > values - first)) {
                            // LCOV_EXCL_START
                            VL_FATAL_MT(__FILE__, __LINE__, "randomize",
                                        "Internal: dist piece wraps");
                            // LCOV_EXCL_STOP
                        }
                        w.pieces.push_back({first, pieceCount, perValue});
                    }
                }
            } else if (targetp) {
                for (const FastRange& range : targetp->ranges) {
                    w.pieces.push_back({range.lo, range.hi - range.lo + 1, 1.0});
                }
            } else {
                usable = false;
                break;
            }
            // Of values of one run, the moves of the chain of drawWeightedComposition reach
            // every composition; between runs apart they may move elements rarely, as the
            // elements of {1, [120:128]} keep about how many take the larger. Of items that
            // overlap, a value's weight is the sum of theirs, as drawn alone (see solveDist).
            std::sort(w.pieces.begin(), w.pieces.end(),
                      [](const ValuePiece& a, const ValuePiece& b) { return a.first < b.first; });
            QData runEnd = w.pieces.front().first + w.pieces.front().count;
            for (const ValuePiece& piece : w.pieces) {
                gapped |= piece.first > runEnd;
                runEnd = std::max(runEnd, piece.first + piece.count);
            }
            QData high = 0;
            for (const ValuePiece& piece : w.pieces) {
                w.total += piece.weight * static_cast<double>(piece.count);
                high = std::max(high, piece.first + piece.count - 1);
            }
            most += high;
            weights.push_back(std::move(w));
            drawn.names.push_back(std::move(termName));
            drawn.sitesp.push_back(sitep);
        }
        // Of runs apart too many to count exactly, drawn by runs if each is of the same weights
        const bool byRuns
            = weighted && gapped && !vl_compositionExact(group.terms.size(), hint.value);
        if (byRuns && std::any_of(weights.begin(), weights.end(), [&](const ValueWeights& w) {
                const std::vector<ValuePiece>& firstPieces = weights.front().pieces;
                return w.pieces.size() != firstPieces.size()
                       || !std::equal(w.pieces.begin(), w.pieces.end(), firstPieces.begin(),
                                      [](const ValuePiece& a, const ValuePiece& b) {
                                          return a.first == b.first && a.count == b.count
                                                 && a.weight == b.weight;
                                      });
            })) {
            continue;
        }
        // Of a sum that cannot wrap
        if (!usable || hint.value > most || (hint.width < VL_QUADSIZE && (most >> hint.width))) {
            continue;
        }
        bool made = false;
        if (byRuns) {
            made = drawGappedComposition(rngr, weights.front(), group.terms.size(), hint.value,
                                         drawn.values);
        } else if (weighted) {
            made = drawWeightedComposition(rngr, weights, hint.value, drawn.values);
        } else {
            std::vector<QData> parts;
            made = drawComposition(rngr, targetp->ranges, group.terms.size(), hint.value, parts);
            for (const QData part : parts)
                drawn.values.push_back(targetp->ranges.front().lo + part);
        }
        if (made) drawns.push_back(std::move(drawn));
    }
    if (drawns.empty()) return 0;
    const int bounded = relaxedChecks(sess, lift);  // A check follows
    std::iostream& os = sess.os();
    // Of each sum drawn, the assertion of its values
    std::vector<std::string> pins;
    pins.reserve(drawns.size());
    for (size_t k = 0; k < drawns.size(); ++k) {
        const Drawn& drawn = drawns[k];
        const int width = drawn.groupp->terms.front().width;
        std::string pin = "(and";
        for (size_t i = 0; i < drawn.names.size(); ++i) {
            pin += " (= " + drawn.names[i] + " (_ bv" + std::to_string(drawn.values[i]) + ' '
                   + std::to_string(width) + "))";
        }
        pins.push_back(pin + ')');
    }
    // Asserted, so a satisfied check leaves a model of them, the solve's if no member is free
    const auto assertPins = [&]() VL_REQUIRES(sess.m_mutex) {
        for (size_t k = 0; k < pins.size(); ++k) {
            os << "(declare-fun __Vpre" << k << " () Bool)\n(assert (=> __Vpre" << k << ' '
               << pins[k] << "))\n(assert __Vpre" << k << ")\n";
        }
        os << "(check-sat)\n";
    };
    assertPins();
    const VlSolverStatus status = sess.readStatus();
    heldr = read && status == VlSolverStatus::SAT && applyModel(sess);
    VlSolverStatus pinned = status;
    if (relaxedEnd(sess, lift, bounded, status)) {
        // Cut short, of slow hard constraints: the sums asserted, without a limit, at level 0 of
        // the session built again, a check the solve makes anyway
        unlimitedLevel0(sess, lift, rebuild);
        assertPins();
        pinned = sess.readStatus();
        heldr = read && pinned == VlSolverStatus::SAT && applyModel(sess);
    }
    if (pinned != VlSolverStatus::SAT) {
        // Else drawn as before, in the session built again without them
        unlimitedLevel0(sess, lift, rebuild);
        return 0;
    }
    m_prePinAsserts.insert(m_prePinAsserts.end(), pins.begin(), pins.end());
    for (const Drawn& drawn : drawns) {
        for (size_t i = 0; i < drawn.names.size(); ++i) {
            const PinTerm& term = drawn.groupp->terms[i];
            m_prePinned.emplace(term.varp, term.elem);
            m_prePinnedTerms.insert(drawn.names[i]);
            if (drawn.sitesp[i]) {
                DistWords words;
                distWords(drawn.values[i], words);
                recordDistValue(*drawn.sitesp[i], words);
            }
        }
    }
    return drawns.size();
}

void VlRandomizerState::resolveFresh(VlRNG& rngr, VlSolverSession& sess,
                                     const std::vector<std::string>& uniqueExprs, uint64_t limit)
    VL_REQUIRES(sess.m_mutex) {
    std::iostream& os = sess.os();
    // Random hashes of the variables' bits make the solution a random one, as spreading
    // would have, at about the cost of the first check; with the softs and picks kept
    emitRetained(sess, uniqueExprs);
    for (int i = 0; i < diversityFreshHashes; ++i) {
        os << "(assert ";
        randomConstraint(os, rngr, 1);
        os << ")\n";
    }
    const VlSolverStatus status = [&]() VL_REQUIRES(sess.m_mutex) {
        const VlSolverLimit limited{sess, limit};
        os << "(check-sat)\n";
        return sess.readStatus();
    }();
    if (status == VlSolverStatus::SAT) {
        m_spreadFailed |= !applyModel(sess);
        return;
    }
    // Hashed out, cut short or failed: solve without them as before, at the incremental cost,
    // under the limit set again after the (reset); if cut short, the values written stand
    emitRetained(sess, uniqueExprs);
    const VlSolverLimit limited{sess, limit};
    os << "(check-sat-assuming ())\n";
    if (sess.readStatus() == VlSolverStatus::SAT) {
        applyModel(sess);
        return;
    }
    // Cut short too: the values found before stand, all of them, and are warned of
    m_spreadCut = true;
}

bool VlRandomizerState::assumeDropping(VlRNG& rngr, VlSolverSession& sess, const std::string& keep,
                                       int first, const std::vector<PinTerm>& terms,
                                       std::vector<bool>& droppedr, int& checksLeftr,
                                       std::vector<bool>* guessedp, std::vector<int>* slotIdsp,
                                       int* satisfiedLeftp, std::unordered_set<int>* droppedRowsp)
    VL_REQUIRES(sess.m_mutex) {
    std::iostream& os = sess.os();
    droppedr.assign(terms.size(), false);
    // The targets of each row chain, by its number, see spreadTerms
    std::unordered_map<int, std::vector<size_t>> rowTargets;
    if (droppedRowsp) {
        for (size_t k = 0; k < terms.size(); ++k) {
            if (terms[k].row >= 0 && !terms[k].rowSelector) rowTargets[terms[k].row].push_back(k);
        }
    }
    if (guessedp) guessedp->assign(terms.size(), false);
    if (slotIdsp) slotIdsp->assign(terms.size(), -1);
    int nslots = 0;
    // Conflicts per part of an array's elements (and pinned value, for a single bit), and
    // whether each of them was among others in its unsat core
    std::map<std::tuple<const VlRandomVar*, int, int, int>, std::pair<int, bool>> slotConflicts;
    // How many more elements may conflict one by one, for parts whose samples all fit: a
    // share of the checks left and a few of the elements, as a constraint that rules out
    // many values (say d[i] < 200) would spend every check so
    std::map<std::tuple<const VlRandomVar*, int, int, int>, int> oneByOneLeft;
    // Into corer, the terms of an unsat core that are not dropped yet
    const auto coreTerms = [&](std::vector<int>& corer) VL_REQUIRES(sess.m_mutex) {
        corer.clear();
        for (const int idx : readUnsatAssumptions(sess)) {
            const int k = idx - first;
            if (k >= 0 && k < static_cast<int>(terms.size()) && !droppedr[k]) corer.push_back(k);
        }
    };
    // A solver need not give a minimal core, and one such as cvc5 names most of the ties
    // checked, so picking among them drops ties that fit. Once a core holds more than a few,
    // the ties left are taken in an order, the widest first and those alike at random, and
    // each conflict is the first tie that conflicts with those before it, so it is in a
    // minimal core: found by checking ever longer prefixes from the one known to fit, then
    // bisecting, and dropped unless the core of its prefix is small, to pick from as usual.
    std::vector<int> order;  // Ties in that order, once a core was large
    size_t fits = 0;  // How many of them are known to fit
    // The next conflict into corer: 1 if found, 0 if every tie left fits, -1 if cut short
    const auto nextConflict = [&](std::vector<int>& corer) VL_REQUIRES(sess.m_mutex) {
        // Only ties left; those of the prefix that fits still fit
        size_t kept = 0;
        size_t keptFits = 0;
        for (size_t i = 0; i < order.size(); ++i) {
            if (droppedr[order[i]]) continue;
            if (i < fits) ++keptFits;
            order[kept++] = order[i];
        }
        order.resize(kept);
        fits = keptFits;
        const auto check = [&](size_t n) VL_REQUIRES(sess.m_mutex) {
            --checksLeftr;
            // Marked in the solver's log as checks of a prefix
            os << "; prefix\n(check-sat-assuming (" << keep;
            for (size_t i = 0; i < n; ++i) os << " __Va" << first + order[i];
            os << "))\n";
            // Not counted as a satisfied check: a prefix fitting is no part of the result
            const VlSolverStatus status = sess.readStatus();
            if (status == VlSolverStatus::UNSAT) coreTerms(corer);
            return status;
        };
        size_t lo = fits;  // A prefix of this many fits
        size_t hi = 0;  // A prefix of this many conflicts, once known
        size_t step = 1;  // Past lo, while hi is not known
        std::vector<int> prefixCore;  // The core of the prefix hi
        while (!hi || hi - lo > 1) {
            if (checksLeftr <= 0) return -1;
            const size_t n = hi ? (lo + hi) / 2 : std::min(lo + step, order.size());
            const VlSolverStatus status = check(n);
            if (status == VlSolverStatus::UNSAT) {
                hi = n;
                prefixCore = corer;
            } else if (status != VlSolverStatus::SAT) {
                return -1;
            } else if (n == order.size()) {
                return 0;
            } else {
                lo = n;
                step *= 2;
            }
        }
        fits = lo;
        if (prefixCore.size() > static_cast<size_t>(diversityCoreFew)) {
            prefixCore.assign(1, order[lo]);
        }
        corer.swap(prefixCore);
        return 1;
    };
    while (checksLeftr > 0) {
        std::vector<int> core;
        if (order.empty()) {
            --checksLeftr;
            os << "(check-sat-assuming (" << keep;
            for (size_t k = 0; k < terms.size(); ++k) {
                if (!droppedr[k]) os << " __Va" << first + k;
            }
            os << "))\n";
            const VlSolverStatus status = sess.readStatus();
            if (status == VlSolverStatus::SAT) return true;
            // Unknown or failure: the solution already written stands
            if (status != VlSolverStatus::UNSAT) return false;
            coreTerms(core);
            if (core.size() > static_cast<size_t>(diversityCoreFew)) {
                for (size_t k = 0; k < terms.size(); ++k) {
                    if (!droppedr[k]) order.push_back(static_cast<int>(k));
                }
                for (size_t i = order.size(); i > 1; --i) {
                    std::swap(order[i - 1], order[VL_RANDOM_RNG_I(rngr) % i]);
                }
                std::stable_sort(order.begin(), order.end(),
                                 [&](int a, int b) { return terms[a].width > terms[b].width; });
            }
        }
        if (!order.empty()) {
            const int found = nextConflict(core);
            if (found == 0) return true;
            if (found < 0) return false;
        }
        // Drop the narrowest term of the core: wide data rarely causes the conflict.
        // The core only names active literals; ones before first are kept literals.
        // A core need not be minimal, so a pick among several is only a guess. Among the
        // same part of several elements of one array, the pick is random: the solver
        // lists a core in its own order, so its first would be the one to change on every
        // call.
        int pick = -1;
        int candidates = 0;
        int ties = 0;  // Candidates like the pick, which is a random one of them
        for (const int k : core) {
            ++candidates;
            if (pick < 0 || terms[k].width < terms[pick].width) {
                pick = k;
                ties = 1;
            } else if (terms[k].width == terms[pick].width && terms[k].varp == terms[pick].varp
                       && terms[k].lsb == terms[pick].lsb
                       && VL_RANDOM_RNG_I(rngr) % static_cast<IData>(++ties) == 0) {
                pick = k;
            }
        }
        if (pick < 0) return false;
        droppedr[pick] = true;
        if (guessedp && candidates > 1) (*guessedp)[pick] = true;
        // The targets of a row chain follow its selector's branch, so go with its tie
        if (droppedRowsp && terms[pick].rowSelector) {
            droppedRowsp->insert(terms[pick].row);
            for (const size_t k : rowTargets[terms[pick].row]) droppedr[k] = true;
        }
        // Once the same part of several elements of an array conflicts, that part of the
        // others likely does too, under one foreach: drop it for all of them, so the array
        // costs a few checks rather than one per element. The elements that conflicted are
        // kept apart, as they may be ones constrained on their own (say the first one).
        // Dropped parts are checked further in solveDiversity, but single bits are not. A
        // single bit dropped with others of its unsat cores is set by those that remain,
        // but one that conflicted alone would be left to the solver, so it is dropped for
        // all only if a few of the other elements cannot take their pin either. A whole
        // element that conflicted alone may be one of the few values a constraint rules
        // out (say d[i] != 0), so it is dropped for all only if one of a few other elements
        // cannot take its pin either: spreading a large array again part by part costs a
        // check whose work grows with the square of its size.
        if (!slotIdsp) continue;
        const PinTerm& pickTerm = terms[pick];
        const auto slotOf = [](const PinTerm& term) {
            return std::make_tuple(term.varp, term.lsb, term.width,
                                   term.width == 1 ? term.value0 : 0);
        };
        std::pair<int, bool>& conflicts = slotConflicts[slotOf(pickTerm)];
        const auto leftIt = oneByOneLeft.find(slotOf(pickTerm));
        const bool spent = leftIt != oneByOneLeft.end() && --leftIt->second < 0;
        if (!spent) {
            if (conflicts.first++ == 0) conflicts.second = true;
            conflicts.second &= candidates > 1;
            if (conflicts.first < diversitySlotConflicts) continue;
        }
        std::vector<size_t> members;
        for (size_t k = 0; k < terms.size(); ++k) {
            if (!droppedr[k] && slotOf(terms[k]) == slotOf(pickTerm)) members.push_back(k);
        }
        const bool single = pickTerm.width == 1;
        bool othersFit = false;
        if (!spent && !conflicts.second && (single || pickTerm.width == pickTerm.varp->width())) {
            othersFit = !single;  // Single bits need one sample to fit, elements all of them
            for (size_t i = 0; i < std::min<size_t>(diversitySlotSamples, members.size()); ++i) {
                if (checksLeftr-- <= 0) return false;
                os << "(check-sat-assuming (" << keep << " __Va"
                   << first + members[diversitySample(i, members.size())] << "))\n";
                const VlSolverStatus sampled = sess.readStatus();
                // Cut short or failed: the solution already written stands
                if (sampled != VlSolverStatus::SAT && sampled != VlSolverStatus::UNSAT) {
                    return false;
                }
                const bool fit = sampled == VlSolverStatus::SAT;
                if (fit && --*satisfiedLeftp <= 0) checksLeftr = 0;
                if (single == fit) {
                    othersFit = fit;
                    break;
                }
            }
        }
        if (othersFit) {
            // They go one by one, and whole elements from now on, up to a few: sampling them
            // again would spend the satisfied checks a large array needs
            conflicts.first = single ? 0 : std::numeric_limits<int>::min();
            if (!single) {
                oneByOneLeft[slotOf(pickTerm)] = std::min<int>(checksLeftr / diversitySlotShare,
                                                               members.size() / diversitySlotFew);
            }
            continue;
        }
        for (const size_t k : members) {
            droppedr[k] = true;
            (*slotIdsp)[k] = nslots;
        }
        ++nslots;
    }
    return false;
}

bool VlRandomizerState::readValues(VlSolverSession& sess, const std::vector<PinTerm>& terms,
                                   std::vector<std::string>& valuesr, std::string* errorp)
    VL_REQUIRES(sess.m_mutex) {
    std::string reply;
    if (!sess.readSExpr(reply)) return false;
    if (isSolverError(reply)) {
        if (errorp) {
            *errorp = reply;
        } else {
            sess.warnReply(reply);
        }
        return false;
    }
    // Each value is the last term of its (term value) pair
    std::istringstream is{reply};
    char c = 0;
    is >> c;  // The '(' opening the readSExpr-balanced reply
    while (is >> c && c == '(') {
        if (valuesr.size() == terms.size()) return false;
        (void)readSMTTerm(is);
        std::string value = readSMTLastTerm(is);
        const int width = terms[valuesr.size()].width;
        smtIndexedToBinary(value, width);
        if (!validSMTNum(value) || !smtValueOfWidth(value, width)) return false;
        valuesr.push_back(value);
    }
    return c == ')' && valuesr.size() == terms.size();
}

//======================================================================
// Weighted draws of dists, see VlRandomizerState::solveDist

// Uniform values tried in a bucket
static constexpr int distPointTrials = 8;
// Trials, each a solver check, all the dists of a solve share; and those each dist may use
// beyond them: of its bucket and of each value tried
static constexpr int distMaxTrials = 256;
static constexpr int distSiteTrials = 1 + distPointTrials;
// Dists of an array in a row whose draws leave the solution they started from, and dists left of
// it to draw, from which these are tested for values the constraints fix (see distFixed), whose
// draws then take many times the work of the test
static constexpr size_t distFixedMin = 16;
// Dists of an array from which the first solve of an object to draw them tests them too. For fewer
// an object solved once gains nothing, but does not pay for a test in vain, a tenth of the solve
static constexpr size_t distFixedFirst = 512;
// Bytes of the sets of dists and constraints whose answers are kept, unless the last has more
static constexpr size_t distFixedBytesMax = 4 * 1024 * 1024;
// Solves the first of an object's tests in vain in a row pauses those of the array for, each
// further one twice as many, up to the most, as state in the constraints that changes from call
// to call makes each test another; likewise the spreading of a layer that ran out
static constexpr uint32_t distPauseMin = 4;
static constexpr uint32_t distPauseMax = 64;

using VlDistWords = std::vector<EData>;

// A uniform value below limit, which is nonzero, of as many words: random words below its most
// significant bit, each draw of them below it with a probability over a half
static void vl_distBelow(VlRNG& rngr, const VlDistWords& limit, VlDistWords& valuer) {
    const int words = static_cast<int>(limit.size());
    const int bits = VL_MOSTSETBITP1_W(words, WDataInP::external(limit.data()));
    const int used = VL_WORDS_I(bits);
    valuer.assign(words, 0);
    do {
        for (int i = 0; i < used; ++i) valuer[i] = static_cast<EData>(rngr.rand64());
        valuer[used - 1] &= VL_MASK_E(bits);
    } while (!VL_LT_W(words, WDataInP::external(valuer.data()), WDataInP::external(limit.data())));
}

// The SMT-LIB literal of the low width bits of value, hexadecimal if whole digits; value may
// have fewer words, of zeros
static std::string vl_distLiteral(VlDistWords value, int width) {
    value.resize(std::max<size_t>(value.size(), VL_WORDS_I(width)), 0);
    std::ostringstream os;
    if (width % 4 == 0) {
        os << "#x" << std::hex;
        for (int digit = width / 4 - 1; digit >= 0; --digit) {
            os << ((value[VL_BITWORD_E(digit * 4)] >> VL_BITBIT_E(digit * 4)) & 0xf);
        }
    } else {
        os << "#b";
        for (int bit = width - 1; bit >= 0; --bit) {
            os << (VL_BITISSET_E(value[VL_BITWORD_E(bit)], bit) ? '1' : '0');
        }
    }
    return os.str();
}

bool VlRandomizerState::distDraws() const {
    if (m_checkOnly || m_sizeSolve || funcPreRound()) return false;
    // A soft one only while its soft constraint is, see disable_soft
    const std::unordered_set<uint32_t> softIds{m_softIds.begin(), m_softIds.end()};
    return std::any_of(m_dists.begin(), m_dists.end(), [&](const DistSite& site) {
        return !site.soft || softIds.count(site.softId);
    });
}

bool VlRandomizerState::distKept(const DistSite& site) const {
    return !site.soft || (site.softId < m_softKept.size() && m_softKept[site.softId]);
}

void VlRandomizerState::dist_add(bool isSoft, std::string target, const char* filename,
                                 uint32_t linenum, int width, bool rangeMass, uint32_t column) {
    DistSite site;
    site.target = std::move(target);
    site.width = width;
    site.soft = isSoft;
    site.rangeMass = rangeMass;
    // Of the soft constraint added next
    if (isSoft) site.softId = m_softIdNext;
    site.filename = filename;
    site.linenum = linenum;
    site.column = column;
    m_dists.push_back(std::move(site));
}

std::vector<std::string> VlRandomizerState::distVarNames(const std::string& target) const {
    std::vector<std::string> names;
    for (const std::string& token : smtTokens(target)) {
        std::vector<std::string> indices;
        std::string name = termVarName(token, indices);
        if (m_vars.count(name)) names.push_back(std::move(name));
    }
    return names;
}

// The buckets of a dist, as one draw takes them: their masses and the counts of their values,
// of words holding each number of the dist and the sum of its masses
class VlDistBuckets final {
    const int m_words;  // Of each number
    VlDistWords m_total;  // Of the masses
    std::vector<VlDistWords> m_masses;  // Of each bucket, zero once it holds no solution
    std::vector<VlDistWords> m_counts;  // Of the values of each bucket
    VlDistWords m_draw;  // Scratch draw
    static void resized(VlDistWords& valuer, int words) { valuer.resize(words, 0); }

public:
    template <typename T_Buckets>
    VlDistBuckets(const T_Buckets& buckets, int width)
        : m_words{[&] {
            // Of the widest number, and a word of carry for the sums
            size_t words = VL_WORDS_I(width + 1);
            for (const auto& bucket : buckets) {
                words = std::max(words, bucket.mass.size());
                for (const auto& piece : bucket.pieces) {
                    words = std::max({words, piece.first.size(), piece.count.size()});
                }
            }
            return static_cast<int>(words) + 1;
        }()} {
        m_total.resize(m_words);
        for (const auto& bucket : buckets) {
            m_masses.push_back(bucket.mass);
            resized(m_masses.back(), m_words);
            VL_ADD_W(m_words, WDataOutP::external(m_total.data()),
                     WDataInP::external(m_total.data()),
                     WDataInP::external(m_masses.back().data()));
            m_counts.emplace_back(m_words);
            for (const auto& piece : bucket.pieces) {
                VlDistWords count = piece.count;
                resized(count, m_words);
                VL_ADD_W(m_words, WDataOutP::external(m_counts.back().data()),
                         WDataInP::external(m_counts.back().data()),
                         WDataInP::external(count.data()));
            }
        }
    }
    bool empty() const { return !VL_MOSTSETBITP1_W(m_words, WDataInP::external(m_total.data())); }
    // A bucket by mass
    size_t choose(VlRNG& rngr) {
        vl_distBelow(rngr, m_total, m_draw);
        size_t chosen = 0;
        while (!VL_LT_W(m_words, WDataInP::external(m_draw.data()),
                        WDataInP::external(m_masses[chosen].data()))) {
            VL_SUB_W(m_words, WDataOutP::external(m_draw.data()),
                     WDataInP::external(m_draw.data()),
                     WDataInP::external(m_masses[chosen].data()));
            ++chosen;
        }
        return chosen;
    }
    // Draw the bucket no more
    void remove(size_t bucket) {
        VL_SUB_W(m_words, WDataOutP::external(m_total.data()), WDataInP::external(m_total.data()),
                 WDataInP::external(m_masses[bucket].data()));
        std::fill(m_masses[bucket].begin(), m_masses[bucket].end(), 0);
    }
    bool single(size_t bucket) const {
        return VL_MOSTSETBITP1_W(m_words, WDataInP::external(m_counts[bucket].data())) == 1;
    }
    // A uniform value of a bucket, of its pieces, at width bits
    template <typename T_Pieces>
    VlDistWords value(VlRNG& rngr, size_t bucket, const T_Pieces& pieces, int width) {
        vl_distBelow(rngr, m_counts[bucket], m_draw);
        for (const auto& piece : pieces) {
            VlDistWords count = piece.count;
            resized(count, m_words);
            if (VL_LT_W(m_words, WDataInP::external(m_draw.data()),
                        WDataInP::external(count.data()))) {
                VlDistWords first = piece.first;
                resized(first, m_words);
                VL_ADD_W(m_words, WDataOutP::external(m_draw.data()),
                         WDataInP::external(m_draw.data()), WDataInP::external(first.data()));
                break;
            }
            VL_SUB_W(m_words, WDataOutP::external(m_draw.data()),
                     WDataInP::external(m_draw.data()), WDataInP::external(count.data()));
        }
        // Wrapping at the width
        for (int i = VL_WORDS_I(width); i < m_words; ++i) m_draw[i] = 0;
        m_draw[VL_WORDS_I(width) - 1] &= VL_MASK_E(width);
        return m_draw;
    }
};

// Check pred with the assertions kept, which it joins if it holds. It is asserted under a
// literal assumed for the check, so that one that fails needs no scope to be taken back, as
// deep scopes slow a solver such as z3 down: asserted for good, the literal keeps it.
VlSolverStatus VlRandomizerState::distProbe(VlSolverSession& sess, const std::string& pred,
                                            DistChecks& checksr) VL_REQUIRES(sess.m_mutex) {
    std::iostream& os = sess.os();
    if (!checksr.pending.empty()) os << "(assert " << std::exchange(checksr.pending, "") << ")\n";
    --checksr.left;
    const std::string lit = "__Vdist" + std::to_string(checksr.lits++);
    os << "(declare-fun " << lit << " () Bool)\n(assert (=> " << lit << ' ' << pred << "))\n";
    os << "(check-sat-assuming (" << lit << "))\n";
    const VlSolverStatus status = sess.readStatus();
    if (status == VlSolverStatus::SAT) checksr.pending = lit;
    return status;
}

// That a dist's target equals value
static std::string vl_distIs(const std::string& target, const VlDistWords& value, int width) {
    return "(= " + target + ' ' + vl_distLiteral(value, width) + ')';
}

VlSolverStatus VlRandomizerState::distBatch(VlRNG& rngr, VlSolverSession& sess,
                                            const std::vector<const DistSite*>& sites,
                                            DistChecks& checksr, std::vector<DistPick>& picksr,
                                            std::vector<std::string>& assertedr)
    VL_REQUIRES(sess.m_mutex) {
    std::string pred = "(and true";
    for (const DistSite* const sitep : sites) {
        VlDistBuckets buckets{sitep->buckets, sitep->width};
        const size_t bucket = buckets.choose(rngr);
        picksr.push_back(
            {bucket, buckets.value(rngr, bucket, sitep->buckets[bucket].pieces, sitep->width)});
        pred += ' ' + vl_distIs(sitep->target, picksr.back().value, sitep->width);
    }
    pred += ')';
    const VlSolverStatus status = distProbe(sess, pred, checksr);
    if (status == VlSolverStatus::SAT) assertedr.push_back("(__Vbv " + pred + ')');
    return status;
}

VlSolverStatus VlRandomizerState::distSample(VlRNG& rngr, VlSolverSession& sess,
                                             const DistSite& site, const DistPick* replayp,
                                             DistChecks& checksr, DistCut& cutr,
                                             std::vector<std::string>& assertedr, DistPick& keptr)
    VL_REQUIRES(sess.m_mutex) {
    VlDistBuckets buckets{site.buckets, site.width};
    const auto newValue = [&](size_t bucket) {
        return buckets.value(rngr, bucket, site.buckets[bucket].pieces, site.width);
    };
    keptr = DistPick{site.buckets.size(), {}};
    // Kept, the value tried
    const auto keepValue = [&](const VlDistWords& value) {
        assertedr.push_back("(__Vbv " + vl_distIs(site.target, value, site.width) + ')');
        keptr.value = value;
    };
    const auto cut = [&](DistCut kind) {
        cutr = kind;
        return VlSolverStatus::SAT;
    };
    // A bucket by mass, among those holding a solution, and a uniform value of it, a value
    // tried first, which if it holds needs no check of the bucket. Weighing each value, a
    // bucket and a value are drawn again while a few trials last, so each value by its weight.
    size_t bucket = 0;
    int trials = 0;  // Of values together with a bucket, weighing each value
    while (true) {
        // The constraints kept hold a solution, of the dist's membership
        if (buckets.empty()) return VlSolverStatus::FAIL;
        if (checksr.left < 1) return cut(DistCut::CHECKS);
        bucket = replayp ? replayp->bucket : buckets.choose(rngr);
        const VlDistWords value = replayp ? replayp->value : newValue(bucket);
        replayp = nullptr;
        VlSolverStatus status
            = distProbe(sess, vl_distIs(site.target, value, site.width), checksr);
        if (status == VlSolverStatus::SAT) {
            keepValue(value);
            return status;
        }
        if (status != VlSolverStatus::UNSAT) return status;
        // A bucket of one value holds no solution then, which leaves the others' odds
        if (!buckets.single(bucket)) {
            if (!site.rangeMass && ++trials < distPointTrials) continue;
            if (checksr.left < 1) return cut(DistCut::CHECKS);
            std::string pred = "(or false";
            for (const DistPiece& piece : site.buckets[bucket].pieces) {
                if (VL_MOSTSETBITP1_W(piece.count.size(), WDataInP::external(piece.count.data()))
                    > static_cast<IData>(site.width)) {
                    pred += " true";  // Every value
                } else {
                    pred += " (bvult (bvsub " + site.target + ' '
                            + vl_distLiteral(piece.first, site.width) + ") "
                            + vl_distLiteral(piece.count, site.width) + ')';
                }
            }
            pred += ')';
            status = distProbe(sess, pred, checksr);
            if (status == VlSolverStatus::SAT) {
                assertedr.push_back("(__Vbv " + pred + ')');
                keptr.bucket = bucket;
                break;
            }
            if (status != VlSolverStatus::UNSAT) return status;
        }
        // Each bucket rejected takes a check of the limited ones, so the draws walk the
        // buckets fewer times than there are checks
        buckets.remove(bucket);
    }
    // Further uniform values of the bucket kept, else the solver's
    for (int trial = 1; trial < distPointTrials; ++trial) {
        if (checksr.left < 1) return cut(DistCut::CHECKS);
        const VlDistWords value = newValue(bucket);
        const VlSolverStatus status
            = distProbe(sess, vl_distIs(site.target, value, site.width), checksr);
        if (status == VlSolverStatus::SAT) {
            keepValue(value);
            return status;
        }
        if (status != VlSolverStatus::UNSAT) return status;
    }
    return cut(DistCut::POINT);
}

static bool smtBitBlastCostly(const std::string& term);

// The arrays of the sites, by name, those to be tested (see distFixed), of dists enough, more in
// the first solve that draws them (see distFixedFirst), and whose tests are not paused, with the
// values their elements hold before the draws
std::unordered_map<std::string, VlRandomizerState::DistArray>
VlRandomizerState::distArrays(const std::vector<const DistSite*>& sites) {
    std::unordered_map<std::string, size_t> dists;  // Of each variable
    for (const DistSite* const sitep : sites) {
        std::vector<std::string> indices;
        ++dists[termVarName(sitep->target, indices)];
    }
    std::unordered_map<std::string, DistArray> arrays;
    for (const auto& pair : dists) {
        const auto varIt = m_vars.find(pair.first);
        if (pair.second < 2 * distFixedMin || varIt == m_vars.end()) continue;
        const auto pauseIt = distPauses().arrays.emplace(pair.first, DistPause{});
        if (pauseIt.second && pair.second < distFixedFirst) continue;
        DistPause& pause = pauseIt.first->second;
        if (pause.skips) {
            --pause.skips;
            continue;
        }
        const VlRandomVar& var = *varIt->second;
        DistArray& array = arrays[pair.first];
        for (int j = 0; j < var.elementCount(); ++j) {
            std::ostringstream term;
            std::ostringstream value;
            var.emitElement(term, j);
            var.emitConcreteValue(value, j);
            array.written.emplace(term.str().substr(1), value.str());  // Past the space before it
        }
    }
    return arrays;
}

// Whether a draw of site, which kept a value, or else a bucket, may leave the value written
bool VlRandomizerState::distAgrees(const DistSite& site, const DistPick& kept,
                                   const std::string& written) {
    VlDistWords value(VL_WORDS_I(site.width));
    parseSMTNum(site.width, WDataOutP::external(value.data()), written);
    if (!kept.value.empty()) {
        return vl_distLiteral(kept.value, site.width) == vl_distLiteral(value, site.width);
    }
    if (kept.bucket == site.buckets.size()) return false;
    const std::vector<DistPiece>& pieces = site.buckets[kept.bucket].pieces;
    return std::any_of(pieces.begin(), pieces.end(), [&](const DistPiece& piece) {
        // As the bucket's check, value - first < count, wrapping at the width
        const size_t words = std::max({value.size(), piece.first.size(), piece.count.size()});
        VlDistWords offset = value;
        VlDistWords first = piece.first;
        VlDistWords count = piece.count;
        for (VlDistWords* const wordsp : {&offset, &first, &count}) wordsp->resize(words, 0);
        VL_SUB_W(words, WDataOutP::external(offset.data()), WDataInP::external(offset.data()),
                 WDataInP::external(first.data()));
        std::fill(offset.begin() + value.size(), offset.end(), 0);
        offset[value.size() - 1] &= VL_MASK_E(site.width);
        return VL_LT_W(words, WDataInP::external(offset.data()), WDataInP::external(count.data()));
    });
}

// The sites from the one numbered first of array, if the constraints kept leave each of them only
// the value written before the draws, as a draw by weight finds it again, after checks of all the
// constraints; else none. Tested by one check that some can take another value, which the side
// solver makes, so if one can the draws are the same as without it. It is of the constraints
// alone, so its answer, kept for the calls of the same ones, depends on no call before; without
// those slow to solve, so fewer may be found fixed; and of a literal assumed, as z3 solves chains
// of sums many times faster so.
std::vector<size_t> VlRandomizerState::distFixed(VlSolverSession& sess,
                                                 const std::vector<const DistSite*>& sites,
                                                 size_t first, const DistArray& array)
    VL_REQUIRES(sess.m_mutex) {
    std::vector<size_t> members;
    std::string pred = "(or false";
    std::ostringstream os;
    for (size_t i = first; i < sites.size(); ++i) {
        const auto it = array.written.find(sites[i]->target);
        if (it == array.written.end()) continue;
        members.push_back(i);
        os << it->first << ' ';
        pred += " (distinct " + it->first + ' ' + it->second + ')';
    }
    if (members.size() < distFixedMin) return {};
    os << "\n(reset)\n";
    if (sess.takesLimit()) VlSolverSession::emitLimit(os, boundedLimit() / diversityFreshLimit);
    emitSetLogic(os, solverLogic(), usesConstArrays());
    emitDefines(os);
    emitDeclares(os, false);
    std::vector<std::string> terms = keptTerms();
    terms.insert(terms.end(), m_constraints.begin(), m_constraints.end());
    terms.erase(std::remove_if(terms.begin(), terms.end(), smtBitBlastCostly), terms.end());
    emitExtraAsserts(os, terms);
    const std::string text = os.str();
    // Once it failed, no answer kept is used either, so none depends on what was asked before
    std::iostream* const sidep = sess.sideSolver();
    if (!sidep) return {};
    const auto it = sess.m_distsFixed.find(text);
    bool fixed = it != sess.m_distsFixed.end() && it->second;
    if (it == sess.m_distsFixed.end()) {
        *sidep << text.substr(text.find('\n') + 1) << "(declare-fun __VdistFree () Bool)\n"
               << "(assert (=> __VdistFree " << pred << ")))\n"
               << "(check-sat-assuming (__VdistFree))\n";
        fixed = sess.sideStatus() == VlSolverStatus::UNSAT;
        sess.m_distsFixedBytes += text.size();
        if (sess.m_distsFixedBytes > distFixedBytesMax) {
            sess.m_distsFixed.clear();
            sess.m_distsFixedBytes = text.size();
        }
        sess.m_distsFixed.emplace(text, fixed);
    }
    if (!fixed) members.clear();
    return members;
}

// The dists solveDist draws
std::vector<const VlRandomizerState::DistSite*> VlRandomizerState::distSites() const {
    std::vector<const DistSite*> sites;
    for (const DistSite& site : m_dists) {
        // Those of the elements prePinSums kept drawn already
        if (distKept(site) && !site.buckets.empty() && !m_prePinnedTerms.count(site.target)) {
            sites.push_back(&site);
        }
    }
    return sites;
}

// Each dist kept, a hard one or one of a soft constraint the relaxation kept, is drawn in
// setup order from the solutions of the constraints and of the draws before it, which stay
// asserted, so its odds are those of its weights among the values it can still take. One
// weighing its items as a whole (IEEE 1800-2023 18.5.3) draws a bucket by mass among those
// holding a solution, then a value of it by uniform trials, else lets the solver give one.
// One weighing each value (IEEE 1800-2017) draws a bucket by mass and a uniform value of it
// until a trial holds a solution, so each value by its weight, else falls back to the whole
// bucket. A first trial of every dist is checked together, which, if it holds, draws them all
// with one check; else they are tried again one by one, so this changes no probability. The
// checks are limited, for each dist a share, after those the dists before it used, leaving a
// first trial to each dist after it; a dist cut short keeps the bucket it holds, which the
// debug output reports. Once the draws of distFixedMin dists of an array in a row, of two checks
// or more on average, leave the solution they started from, those after are tested for values the
// constraints fix, which they keep undrawn (see distFixed); a draw that does not, as of a dist
// not fixed, doubles that count, and tests in vain pause them (see distPauseMin). The draws are
// asserted, also in assertedr for a solve asserting the constraints again; the values of the draws
// are written, or left in the solver's model for the spreading that follows (deferredr, see
// distWritten).
VlSolverStatus VlRandomizerState::solveDist(VlRNG& rngr, VlSolverSession& sess,
                                            std::vector<std::string>& assertedr, bool& deferredr)
    VL_REQUIRES(sess.m_mutex) {
    deferredr = false;
    m_distWitnessed = 0;
    const std::vector<const DistSite*> sites = distSites();
    if (sites.empty()) return VlSolverStatus::SAT;
    const auto cutShort = [&](VlSolverStatus status) VL_REQUIRES(sess.m_mutex) {
        return status == VlSolverStatus::UNKNOWN && sess.limited();
    };
    const int count = static_cast<int>(sites.size());
    DistChecks checks{distMaxTrials + distSiteTrials * count, 0, ""};
    std::vector<DistPick> picks;
    VlSolverStatus batched = count > 1 ? distBatch(rngr, sess, sites, checks, picks, assertedr)
                                       : VlSolverStatus::UNSAT;
    // Cut short, the dists are drawn one by one, each with a share of the limit, in the session
    // built again, as the solver may answer unknown to every later check of this one; each
    // first trying the value the first trial proposed, so a check cut short changes no value
    // proposed, as a selection of the values slow to check would
    const bool batchCut = cutShort(batched);
    if (batchCut) {
        emitRetained(sess, assertedr);
        batched = VlSolverStatus::UNSAT;
    }
    if (batched != VlSolverStatus::SAT && batched != VlSolverStatus::UNSAT) return batched;
    if (batched == VlSolverStatus::SAT) {
        for (int i = 0; i < count; ++i) recordDistValue(*sites[i], picks[i].value);
    }
    std::unordered_map<std::string, DistArray> arrays;  // Those to test for fixed values
    if (batched == VlSolverStatus::UNSAT) arrays = distArrays(sites);
    std::unordered_set<size_t> fixed;  // The sites keeping a fixed value undrawn
    // Drawn one by one after the first trial was cut short, the values of the draws kept so far
    // are written before the 1st, 2nd, 4th, 8th... next site is drawn, from the last draw's
    // model, so they stand if a later draw and the check after it are both cut short too, and
    // the draws after them are warned of; not otherwise, nor before each site, as reading a
    // whole model per draw costs more than the draws on a class of many dists
    int witnessed = 0;  // The sites whose draws the values written hold
    for (int i = 0; batched == VlSolverStatus::UNSAT && i < count; ++i) {
        const DistSite& site = *sites[i];
        if (batchCut && !checks.pending.empty() && (i & (i - 1)) == 0) {
            if (!applyModel(sess)) return VlSolverStatus::FAIL;
            witnessed = i;
        }
        if (fixed.count(i)) continue;
        const int left = checks.left;
        checks.left = std::min(distMaxTrials + distSiteTrials, left - (count - 1 - i));
        const int share = checks.left;
        DistCut cut = DistCut::NONE;
        DistPick kept;
        const VlSolverStatus status = distSample(
            rngr, sess, site, picks.empty() ? nullptr : &picks[i], checks, cut, assertedr, kept);
        if (cutShort(status)) {
            // This draw and those after are not made; the draws before stand, of a model of
            // the session built again, or, if its check is cut short too, of the values written
            bool written = false;
            const VlSolverStatus wstatus = distWrite(sess, checks, assertedr, written, false);
            warnDistCut(sess, sites, written ? i : witnessed);
            return wstatus == VlSolverStatus::SAT ? status : wstatus;
        }
        if (status != VlSolverStatus::SAT) return status;
        if (!kept.value.empty()) recordDistValue(site, kept.value);
        const int used = share - checks.left;
        checks.left = left - used;
        if (cut != DistCut::NONE) {
            VL_DEBUG_IF(VL_DBG_MSGF("- randomize: %s:%" PRIu32 ": DIST weighting limited: %s\n",
                                    site.filename, site.linenum,
                                    cut == DistCut::POINT
                                        ? "no uniform point found in the selected bucket"
                                        : "sampling limit reached"););
        }
        std::vector<std::string> indices;
        const auto arrayIt = arrays.find(termVarName(site.target, indices));
        if (arrayIt == arrays.end()) continue;
        DistArray& array = arrayIt->second;
        const auto writtenIt = array.written.find(site.target);
        if (writtenIt == array.written.end()) continue;
        if (!distAgrees(site, kept, writtenIt->second)) {
            array.agreed = array.checks = 0;
            array.doubt *= 2;
            continue;
        }
        ++array.agreed;
        array.checks += used;
        if (array.agreed >= array.doubt * distFixedMin && array.checks >= 2 * array.agreed) {
            const std::vector<size_t> found = distFixed(sess, sites, i + 1, array);
            fixed.insert(found.begin(), found.end());
            DistPause& pause = distPauses().arrays[arrayIt->first];
            pause.length = !found.empty() ? 0
                           : pause.length ? std::min(2 * pause.length, distPauseMax)
                                          : distPauseMin;
            pause.skips = pause.length;
            arrays.erase(arrayIt);  // Tested once
        }
    }
    // The model of the draws is left for the spreading, which writes the values it ends with
    // (see distWritten)
    bool written = false;
    const VlSolverStatus wstatus = distWrite(sess, checks, assertedr, written, spreads());
    if (!written && cutShort(wstatus)) warnDistCut(sess, sites, witnessed);
    deferredr = written && spreads();
    m_distWitnessed = witnessed;
    return wstatus;
}

void VlRandomizerState::distWritten(VlSolverSession& sess,
                                    const std::vector<std::string>& asserted)
    VL_REQUIRES(sess.m_mutex) {
    // The spreading wrote no values, as it was cut short or failed: the draws' values are
    // read from a check of them in the session built again, under the limit of the draws; if
    // that is cut short too, the values found before them stand, and the dists are warned of
    if (sess.failed()) return;
    const VlSolverLimit bound{sess, boundedLimit()};
    emitRetained(sess, asserted);
    sess.os() << "(check-sat)\n";
    const VlSolverStatus status = sess.readStatus();
    if (status == VlSolverStatus::SAT) {
        if (!applyModel(sess)) m_spreadFailed = true;
    } else if (status == VlSolverStatus::UNKNOWN && sess.limited()) {
        // Those written before the draws after them stand (see solveDist)
        warnDistCut(sess, distSites(), m_distWitnessed);
    } else {
        m_spreadFailed = true;
    }
}

VlSolverStatus VlRandomizerState::distWrite(VlSolverSession& sess, DistChecks& checksr,
                                            const std::vector<std::string>& asserted,
                                            bool& writtenr, bool defer) VL_REQUIRES(sess.m_mutex) {
    // The values of the draws are read once, after them, from a check of them all, which the
    // spreading starts from. Cut short, it is made again in the session built again, the draws
    // kept asserted again, as the solver may answer unknown to any later check; cut short
    // again, the values written stand, those of the draws kept after a first trial of them all
    // was cut short (see solveDist), or else those before them.
    writtenr = false;
    if (!checksr.pending.empty())
        sess.os() << "(assert " << std::exchange(checksr.pending, "") << ")\n";
    VlSolverStatus status = VlSolverStatus::UNKNOWN;
    if (!sess.cut()) {
        sess.os() << "(check-sat)\n";
        status = sess.readStatus();
    }
    if (sess.cut()) {
        emitRetained(sess, asserted);
        sess.os() << "(check-sat)\n";
        status = sess.readStatus();
    }
    // Not read if deferred, as the spreading that follows starts from it, and writes the values
    // it ends with (see distWritten)
    if (status == VlSolverStatus::SAT) {
        if (!defer && !applyModel(sess)) return VlSolverStatus::FAIL;
        writtenr = true;
    }
    return status;
}

// The warning of a dist not drawn by its weights in time, by the draws or the relaxation
static constexpr const char* distCutMsg
    = "Solver took too long drawing this dist by its weights, so randomize() gave it a value "
      "of the solution found, not drawn by its weights as IEEE 1800-2023 18.5.3 requires; "
      "warned once per dist.";

void VlRandomizerState::warnDistCut(VlSolverSession& sess,
                                    const std::vector<const DistSite*>& sites, size_t from)
    VL_REQUIRES(sess.m_mutex) {
    for (size_t i = from; i < sites.size(); ++i) {
        warnSite(sess, sites[i]->filename, sites[i]->linenum, sites[i]->column, distCutMsg);
    }
}

void VlRandomizerState::recordDistValue(const DistSite& site, const DistWords& value) {
    if (site.width > VL_QUADSIZE || value.empty()) return;
    QData bits = value[0];
    if (value.size() > 1) bits |= static_cast<QData>(value[1]) << VL_EDATASIZE;
    m_distValues[site.valueName.empty() ? site.target : site.valueName]
        = bits & VL_MASK_Q(site.width);
}

// Re-add softs highest-priority first, dropping incompatible ones.
VlSolverStatus VlRandomizerState::relaxSoftConstraints(VlSolverSession& sess,
                                                       const std::function<void()>& rebuild,
                                                       bool hard, bool flat, RelaxLift& lift)
    VL_REQUIRES(sess.m_mutex) {
    m_relaxBaseDepth = sess.depth();  // Before the softs held are pushed
    lift.solved = false;
    if (m_relaxKeep) {
        // A later phase: the softs and dist picks the first kept (see solvePhases), asserted
        // by its check, first in a scope under a limit, then, if cut short, at level 0 of the
        // session built again (see checkFree)
        lift = RelaxLift{};
        lift.kept = keptTerms();
        // With none, its check is made as without a relaxation, before any (push)
        if (lift.kept.empty()) return VlSolverStatus::SAT;
        lift.asserts = lift.kept;
        sess.deferLift(sess.depth());
        return VlSolverStatus::SAT;
    }
    // A soft is kept when it fits the hard constraints and the higher-priority softs kept
    // so far; the last soft has the highest priority. A chunk of softs that fits together
    // is kept as a whole, as each would be on its own. A chunk that conflicts is halved
    // until the dropped soft is found alone (once its first half fits, the rest conflicts
    // without a check), and chunks grow again while they fit. So a few dropped softs among
    // n cost O(log n) checks each, rather than one check per soft; when most softs are
    // dropped, it takes up to about 1.5 checks per soft. Of many softs, once a chunk fits,
    // those left that conflict are dropped at once if they can be (see dropConflicting).
    // The checks are limited, see below.
    std::iostream& os = sess.os();
    m_softUndecided = false;
    RelaxAsserted asserted;
    // In the order they are tried: the other soft constraints, the values a solve of sizes
    // kept, then the picks of the dists, each the last first
    std::vector<const std::string*> softps;
    softps.reserve(m_distPicks.size() + m_softConstraints.size() + m_keptLayerPins.size());
    // The number of each soft tried (m_softIds, m_distPickIds), by its term; a value a solve
    // of sizes kept has none
    std::unordered_map<const std::string*, uint32_t> idOf;
    // The index of each value a solve of sizes kept (m_keptLayerPins), by its term
    std::unordered_map<const std::string*, size_t> pinOf;
    std::vector<uint32_t> heldIds;  // The numbers of those held
#ifdef VL_DEBUG
    // Held only of the same setup made again (see hold_softs), registering as many
    if (VL_UNLIKELY(m_softHold.on && m_softIdNext != m_softHold.count)) {
        VL_FATAL_MT(__FILE__, __LINE__, "randomize",
                    "Internal: soft constraints held of another setup");
    }
#endif
    for (size_t i = m_softConstraints.size(); i-- > 0;) {
        const uint32_t id = m_softIds[i];
        if (m_softHold.on && id < m_softHold.held.size() && m_softHold.held[id]) {
            // Held, so asserted as a hard constraint (see hold_softs), in a scope of this
            // solve, as the softs kept are
            if (heldIds.empty()) sess.push();
            heldIds.push_back(id);
            asserted.heldps.push_back(&m_softConstraints[i]);
            os << "(assert (= #b1 " << m_softConstraints[i] << "))\n";
            continue;
        }
        softps.push_back(&m_softConstraints[i]);
        idOf.emplace(softps.back(), id);
    }
    // The values a solve of sizes kept, below the soft constraints, above the picks, which
    // this solve draws again for the variables the solve of sizes chose with its own
    m_keptLayerPinKept.assign(m_keptLayerPins.size(), false);
    for (size_t i = 0; i < m_keptLayerPins.size(); ++i) {
        softps.push_back(&m_keptLayerPins[i]);
        pinOf.emplace(softps.back(), i);
    }
    for (size_t i = m_distPicks.size(); i-- > 0;) {
        softps.push_back(&m_distPicks[i]);
        idOf.emplace(softps.back(), m_distPickIds[i]);
    }
    bool dropTried = softps.size() < softModelMin;
    // Of many softs, each is named once, so that the checks below and those of
    // dropConflicting, and the reads of which hold, send its name rather than its text,
    // which may be long, each time; a name is a function of no arguments, as SMT-LIB defines
    if (!dropTried) {
        const std::string prefix = "__Vsoft" + std::to_string(m_softNamings++) + '_';
        asserted.names.reserve(softps.size());
        for (size_t i = 0; i < softps.size(); ++i) {
            asserted.names.push_back(prefix + std::to_string(i));
            os << "(define-fun " << asserted.names.back() << " () (_ BitVec 1) " << *softps[i]
               << ")\n";
        }
        for (size_t i = 0; i < softps.size(); ++i) {
            const auto it = idOf.find(softps[i]);
            if (it != idOf.end()) {
                idOf.emplace(&asserted.names[i], it->second);
            } else {
                pinOf.emplace(&asserted.names[i], pinOf.at(softps[i]));
            }
            asserted.namedps.push_back(softps[i]);
            softps[i] = &asserted.names[i];
        }
    }
    // Kept by a check, or holding in a model other than the one held, which is then not the
    // solution
    const auto markKept = [&](size_t from, size_t to, bool inHeld = false) {
        if (!inHeld) lift.solved = false;
        for (size_t i = from; i < to; ++i) {
            asserted.keptps.push_back(softps[i]);
            const auto it = idOf.find(softps[i]);
            if (it != idOf.end()) {
                m_softKept[it->second] = true;
            } else {
                m_keptLayerPinKept[pinOf.at(softps[i])] = true;
            }
        }
    };
    m_softKept.assign(m_softIdNext, false);
    for (const uint32_t id : heldIds) m_softKept[id] = true;
    if (softps.empty()) {
        // The softs held, if any, are what a session built again asserts
        relaxSettled(sess, asserted, flat, lift);
        return VlSolverStatus::SAT;
    }
    // Each check is limited, but those of a relaxation with no hard constraint (hard false), by
    // policy. After a check cut short, z3 can answer unknown to later checks until a (reset), so
    // the session is built again (relaxRebuilt). At the first chunk cut short, and at a soft cut
    // short alone, the hard constraints and the softs kept are checked without it, and their
    // work measured, as the solver reports it: if that check is cut short too, it is made again
    // without a limit. The softs are then checked under a limit sized from that work of this
    // call, at least the usual one, so the softs' decisions depend on this call alone; the
    // softs are never checked without a limit, so one the solver takes long to decide cannot
    // stall the call beyond a multiple of the work of the constraints it must hold with. Else
    // the chunk is halved. A soft cut short alone is kept if it holds in the model of that
    // check, which shows it fits the softs kept, else checked alone first in a session built
    // again under a larger limit (relaxAloneFactor); cut short again, it is undecided. A dist pick
    // undecided is dropped, with the picks after it, as a dist draw cut short is (see solveDist).
    // An undecided soft constraint is dropped alone, warning of it, and the softs after it relaxed
    // as before, as the hard constraints and the softs kept hold without it, so randomize()
    // succeeds (IEEE 1800-2023 18.5.13 drops only a soft constraint that conflicts, so this is a
    // policy for a soft not decided in time); +verilator+solver+soft+fail has randomize() return 0
    // instead.
    const uint64_t usualLimit = hard ? boundedLimit() : 0;
    const VlSolverLimit limit{sess, usualLimit};
    // Each check cut short is followed by relaxRebuilt, so the main check is not answered in a
    // session with one. Nor is a check without a limit made in a scope pushed under it: z3 keeps
    // the limit set when a scope is pushed for every check in it, even once lifted, until a
    // (pop) out of it. Every scope pushed under the limit is above the level the relaxation
    // starts at (the softs held and the names of the softs are in one below), so those scopes
    // are popped, and the softs kept asserted in a scope of their own, before a later check
    // without the limit (unlimitedSession). The model of the relaxation's last check, if it
    // still holds, is read before that, z3 keeping it across the limit lifted.
    const auto settled = [&](VlSolverStatus status) VL_REQUIRES(sess.m_mutex) {
        relaxSettled(sess, asserted, flat, lift);
        return status;
    };
    bool firstCut = true;
    bool aloneSpent = false;  // A soft checked alone was cut short under the larger limit
    uint64_t softLimit = usualLimit;  // That of a single soft, which relaxHard can raise
    m_relaxSlowHard = false;
    if (m_relaxCarried && usualLimit) {
        // The same constraints, solved again for their sizes: found slow, with the limit
        // sized from their work, by the solve before
        m_relaxSlowHard = true;
        m_relaxRaised = softLimit = std::max(usualLimit, m_relaxCarried);
    }
    m_relaxCarried = 0;
    size_t chunk = softps.size();  // First try all of them
    size_t conflictEnd = 0;  // End of the last conflicting chunk, whose rest still conflicts
    for (size_t done = 0; done < softps.size();) {
        chunk = std::min(chunk, softps.size() - done);
        if (done + chunk != conflictEnd) {
            // A chunk of many softs takes more work: its limit grows with it, so a large one
            // is not cut short, and the session built again, for its size alone
            if (softLimit) {
                const uint64_t scale
                    = std::min<uint64_t>(std::max<size_t>(1, chunk / softModelMin), relaxChunkCap);
                sess.limitChecks(std::min(softLimit * scale, diversityCheckLimitMax));
            }
            sess.push();
            for (size_t i = done; i < done + chunk; ++i) {
                os << "(assert (= #b1 " << *softps[i] << "))\n";
            }
            os << "(check-sat)\n";
            VlSolverStatus status = sess.readStatus();
            if (status == VlSolverStatus::UNKNOWN && sess.limited()) {
                sess.limitChecks(softLimit);
                relaxRebuilt(sess, rebuild, asserted);
                bool model = true;  // The last check gave a model, see relaxHard
                bool held = false;  // That model is the one held (see relaxHard)
                int pending = -1;  // Whether the soft cut short alone holds in it, if known
                if (m_relaxSlowHard) {
                    // Measured once: the check of the softs kept after a cut is cut short too
                    model = false;
                } else if (std::exchange(firstCut, false) || chunk == 1) {
                    status = relaxHard(sess, rebuild, asserted, usualLimit, flat, lift,
                                       chunk == 1 ? softps[done] : nullptr, model, held, pending);
                    // The main check finds the constraints conflict
                    if (status == VlSolverStatus::UNSAT) return settled(VlSolverStatus::SAT);
                    if (status != VlSolverStatus::SAT) return status;
                    softLimit = sess.limit();
                }
                if (chunk > 1) {
                    chunk /= 2;
                    continue;
                }
                // Holding in the model of the softs kept, it fits them
                bool holds = false;
                if (pending >= 0) {
                    holds = pending;
                } else if (model && !softHolds(sess, *softps[done], holds)) {
                    return VlSolverStatus::FAIL;
                }
                if (holds) {
                    sess.push();
                    os << "(assert (= #b1 " << *softps[done] << "))\n";
                    markKept(done, done + 1, held);
                    ++done;
                    continue;
                }
                // Else a soft constraint is checked alone, the first check of the session built
                // again; a dist pick is dropped at once, as a dist draw cut short is, and so is
                // a value a solve of sizes kept, which is no soft constraint of the user's
                const auto idIt = idOf.find(softps[done]);
                const bool pin = idIt == idOf.end();
                const bool pick = pin || softSite(idIt->second).pick;
                if (!pick) {
                    if (!aloneSpent) {
                        sess.limitChecks(
                            std::min(std::max(softLimit, usualLimit * relaxAloneFactor),
                                     diversityCheckLimitMax));
                    }
                    relaxRebuilt(sess, rebuild, asserted);
                    sess.push();
                    os << "(assert (= #b1 " << *softps[done] << "))\n";
                    os << "(check-sat)\n";
                    status = sess.readStatus();
                    if (status == VlSolverStatus::SAT) {
                        sess.markSatisfied();
                        markKept(done, done + 1);
                        ++done;
                        continue;
                    }
                    if (status == VlSolverStatus::UNSAT) {
                        sess.pop();
                        // Dropped, conflicting: a chunk of it alone, whose rest may fit
                        conflictEnd = done + 1;
                        ++done;
                        continue;
                    }
                    if (status != VlSolverStatus::UNKNOWN || !sess.limited()) return status;
                    relaxRebuilt(sess, rebuild, asserted);
                    aloneSpent = true;
                    if (!Verilated::threadContextp()->solverSoftFail()) {
                        warnUndecided(sess, idIt->second, true);
                        // Dropped alone; the conflicting chunk it was in is no longer known
                        conflictEnd = 0;
                        ++done;
                        continue;
                    }
                }
                if (!pin) warnUndecided(sess, idIt->second, pick);
                // The picks of lower priority dropped with a pick, all after it
                for (size_t i = done + 1; pick && i < softps.size(); ++i) {
                    const auto it = idOf.find(softps[i]);
                    if (it != idOf.end() && softSite(it->second).pick) {
                        warnUndecided(sess, it->second, true);
                    }
                }
                m_softUndecided = !pick;
                return pick ? settled(VlSolverStatus::SAT) : VlSolverStatus::UNKNOWN;
            }
            if (status != VlSolverStatus::SAT && status != VlSolverStatus::UNSAT) return status;
            if (status == VlSolverStatus::SAT) {
                sess.markSatisfied();
                markKept(done, done + chunk);
                done += chunk;
                if (!dropTried && done < softps.size()) {
                    dropTried = true;
                    bool allHold = false;
                    const size_t before = softps.size();
                    status = dropConflicting(sess, softps, done, allHold);
                    // Cut short, none is dropped
                    if (status == VlSolverStatus::UNKNOWN) {
                        relaxRebuilt(sess, rebuild, asserted);
                        status = VlSolverStatus::SAT;
                    }
                    if (status != VlSolverStatus::SAT) return status;
                    if (allHold) {
                        markKept(done, softps.size());
                        if (done < softps.size()) {
                            sess.push();
                            for (size_t i = done; i < softps.size(); ++i) {
                                os << "(assert (= #b1 " << *softps[i] << "))\n";
                            }
                        }
                        return settled(VlSolverStatus::SAT);
                    }
                    // With softs dropped, the conflicting chunk is no longer known
                    if (softps.size() != before) {
                        chunk = softps.size() - done;
                        conflictEnd = 0;
                        continue;
                    }
                }
                chunk = done < conflictEnd ? conflictEnd - done : chunk * 2;
                continue;
            }
            sess.pop();
            conflictEnd = done + chunk;
        }
        if (chunk == 1) {
            ++done;  // Dropped
        } else {
            chunk /= 2;
        }
    }
    return settled(VlSolverStatus::SAT);
}

void VlRandomizerState::relaxSettled(VlSolverSession& sess, const RelaxAsserted& asserted,
                                     bool flat, RelaxLift& lift) VL_REQUIRES(sess.m_mutex) {
    // What unlimitedLevel0 builds the session again with, also after a relaxation without a
    // limit, as of a solver that takes none, and unlimitedSession if the limit is lifted below
    lift.defs.clear();
    lift.asserts.clear();
    lift.kept.clear();
    for (size_t i = 0; i < asserted.names.size(); ++i) {
        lift.defs.push_back("(define-fun " + asserted.names[i] + " () (_ BitVec 1) "
                            + *asserted.namedps[i] + ")\n");
    }
    for (const std::string* const heldp : asserted.heldps) lift.asserts.push_back(*heldp);
    for (const std::string* const keptp : asserted.keptps) {
        lift.asserts.push_back(*keptp);
        lift.kept.push_back(*keptp);
    }
    if (sess.limited()) {
        // The softs held, and the names of the softs if named, are in a scope of their own
        // below those of the checks
        const int level = m_relaxBaseDepth + !asserted.heldps.empty();
        const int limitedDepth = sess.limitedDepth();
        const bool scoped = limitedDepth > level;
        // The model of the last check holds: of a solver other than z3, only if no scope pushed
        // under the limit is left
        const bool held = sess.modelHolds() && (sess.isZ3() || limitedDepth < 0);
        sess.limitChecks(0);
        if (limitedDepth >= 0 && !scoped) {
            // Every scope pushed under the limit is above level
            VL_FATAL_MT(__FILE__, __LINE__, "randomize",  // LCOV_EXCL_LINE
                        "Internal: a scope pushed under the limit at a relaxation's base level");
        } else {
            lift.direct = flat && m_relaxSlowHard;
            sess.deferLift(level);
            if (held) sess.markSatisfied();
            // Else the solve's next check is made first in a scope under a limit (see
            // checkFree)
        }
    }
}

uint64_t VlRandomizerState::relaxWorkLimit(uint64_t usual, uint64_t work) {
    return std::min(std::max(usual, work * relaxWorkFactor), diversityCheckLimitMax);
}

VlSolverStatus VlRandomizerState::relaxHard(VlSolverSession& sess,
                                            const std::function<void()>& rebuild,
                                            const RelaxAsserted& asserted, uint64_t usualLimit,
                                            bool flat, RelaxLift& lift,
                                            const std::string* pendingp, bool& modelr, bool& heldr,
                                            int& pendingr) VL_REQUIRES(sess.m_mutex) {
    // The hard constraints and the softs kept, in the session just built again, whose scope of
    // the softs kept is not pushed under a limit, so one set in place holds for this check
    std::iostream& os = sess.os();
    const uint64_t softLimit = sess.limit();
    // Also with no soft held, named or kept, that of the hard constraints alone, under the
    // limit: their check without one, at level 0, can take many times longer than one under
    // z3's incremental solver on some constraints, so is made only once they are shown slow
    os << "(check-sat)\n";
    VlSolverStatus status = sess.readStatus();
    if (status != VlSolverStatus::UNKNOWN || !sess.limited()) return status;
    // Cut short: the hard constraints alone, the softs held among them, without a limit, at
    // level 0 of the session built again, their work measured, as the solver reports it; the
    // softs kept, which fit them (the last check of a chunk that kept them showed it), are not
    // checked without a limit. At level 0, as z3 decides a check made before any (push) by a
    // solver that on some constraints is many times faster than the incremental one it uses
    // after, and at most a little slower on others: a long check is not left to the latter
    sess.limitChecks(0);
    level0Rebuilt(sess, rebuild);
    for (const std::string* const heldp : asserted.heldps) {
        os << "(assert (= #b1 " << *heldp << "))\n";
    }
    const uint64_t before = solverWork(sess);
    os << "(check-sat)\n";
    status = sess.readStatus();
    const uint64_t after = before != workUnknown ? solverWork(sess) : workUnknown;
    // The main check finds the constraints conflict
    if (status != VlSolverStatus::SAT) return status;
    // Once found slow, the hard constraints stay so for the relaxation, though a later check
    // passes under the raised limit
    m_relaxSlowHard = true;
    // The softs are checked under a limit sized from this call's work of the hard constraints;
    // of a solver that does not report its work, the largest
    const uint64_t need = after != workUnknown && after > before
                              ? relaxWorkLimit(usualLimit, after - before)
                              : diversityCheckLimitMax;
    m_relaxRaised = std::max(softLimit, need);
    sess.limitChecks(m_relaxRaised);
    // With no soft held or named, the softs kept, and the soft cut short alone, if any, are
    // evaluated in that model: if the softs kept hold in it, it shows they fit, with no check
    // of them. Of a flat solve, it is held: if no soft is kept after it but those holding in
    // it, it is the solution, and the solve's main check, which would solve the same
    // constraints again, is not made (see relaxSettled)
    bool allHold = asserted.heldps.empty() && asserted.names.empty();
    for (const std::string* const keptp : asserted.keptps) {
        bool holds = false;
        if (!allHold || !softHolds(sess, *keptp, holds) || !holds) allHold = false;
    }
    if (allHold && pendingp) {
        bool holds = false;
        if (softHolds(sess, *pendingp, holds)) pendingr = holds;
    }
    if (allHold && flat) {
        lift.held = HeldModel{};
        m_heldModelp = &lift.held;
        lift.solved = applyModelImp(sess);
        m_heldModelp = nullptr;
        heldr = lift.solved;
    }
    // With none kept, that check is of the relaxation's base, its model one the softs after read
    if (allHold && asserted.keptps.empty()) {
        m_relaxBaseDepth = sess.depth();
        return status;
    }
    if (allHold) {
        relaxRebuilt(sess, rebuild, asserted);
        modelr = false;
        return status;
    }
    // Else the softs kept with them, under that limit, a model of which the softs after read
    relaxRebuilt(sess, rebuild, asserted);
    os << "(check-sat)\n";
    status = sess.readStatus();
    if (status == VlSolverStatus::UNKNOWN && sess.limited()) {
        // They fit all the same, though with no model now
        relaxRebuilt(sess, rebuild, asserted);
        modelr = false;
        status = VlSolverStatus::SAT;
    }
    return status;
}

uint64_t VlRandomizerState::solverWork(VlSolverSession& sess) VL_REQUIRES(sess.m_mutex) {
    // z3 reports it as :rlimit-count, which its :reproducible-resource-limit bounds per check,
    // in its statistics, which have none before the first check
    if (!sess.isZ3()) return workUnknown;
    sess.os() << "(get-info :all-statistics)\n";
    std::string reply;
    if (!::readSExpr(sess.os(), reply) || reply.compare(0, 2, "(:") != 0) return workUnknown;
    static const std::string key = ":rlimit-count";
    const size_t at = reply.find(key);
    if (at == std::string::npos) return 0;
    return std::strtoull(reply.c_str() + at + key.size(), nullptr, 10);
}

bool VlRandomizerState::softHolds(VlSolverSession& sess, const std::string& soft, bool& holdsr)
    VL_REQUIRES(sess.m_mutex) {
    sess.os() << "(get-value (" << soft << "))\n";
    std::string reply;
    // A reply that is not a model, as unsupported, gives no witness: the soft is then checked
    // in a session built again (see relaxSoftConstraints)
    if (!::readSExpr(sess.os(), reply)) {
        holdsr = false;
        return !sess.os().fail();
    }
    // ((soft v)), v a literal of one bit, plain or indexed
    const std::vector<std::string> tokens = smtTokens(reply);
    std::string value;
    if (smtToken(tokens, 0) == "(" && smtToken(tokens, 1) == "(" && tokens.size() > 2) {
        size_t i = smtTermEnds(tokens)[2];
        if (!smtReadLiteral(tokens, i, 1, &value) || smtToken(tokens, i) != ")") value.clear();
    }
    holdsr = value == "#b1";
    return true;
}

void VlRandomizerState::relaxRebuilt(VlSolverSession& sess, const std::function<void()>& rebuild,
                                     const RelaxAsserted& asserted) VL_REQUIRES(sess.m_mutex) {
    std::iostream& os = sess.os();
    const uint64_t checkLimit = sess.limit();
    // Without the limit, but for the scope of the softs kept and the checks in it, as z3 keeps
    // the limit set when a scope is pushed for every check in it (see relaxSoftConstraints)
    sess.limitChecks(0);
    // Back to a kept base unless a check was cut short
    sess.restart();
    rebuild();
    m_relaxBaseDepth = sess.depth();
    if (!asserted.heldps.empty()) sess.push();
    for (const std::string* const heldp : asserted.heldps) {
        os << "(assert (= #b1 " << *heldp << "))\n";
    }
    for (size_t i = 0; i < asserted.names.size(); ++i) {
        os << "(define-fun " << asserted.names[i] << " () (_ BitVec 1) " << *asserted.namedps[i]
           << ")\n";
    }
    sess.push();
    for (const std::string* const keptp : asserted.keptps) {
        os << "(assert (= #b1 " << *keptp << "))\n";
    }
    // Set in place, so it holds for the checks in that scope, and for those of the scopes
    // pushed above it, but can be set again in place (see relaxHard)
    sess.limitChecks(checkLimit);
}

void VlRandomizerState::unlimitedSession(VlSolverSession& sess, const RelaxLift& lift)
    VL_REQUIRES(sess.m_mutex) {
    // The scopes pushed under the limit popped, the softs kept asserted in a scope of their own,
    // by their names if named: the checks that follow, of a solution found or a phase over a
    // kept base, are limited, or by z3's incremental solver, of what the session learned
    const int depth = sess.liftDepth();
    if (depth < 0) return;
    sess.popTo(depth);
    sess.push();
    for (const std::string& kept : lift.kept) sess.os() << "(assert (= #b1 " << kept << "))\n";
}

void VlRandomizerState::unlimitedLevel0(VlSolverSession& sess, const RelaxLift& lift,
                                        const std::function<void()>& rebuild)
    VL_REQUIRES(sess.m_mutex) {
    // The session built again, the softs held and kept asserted at its base level, in no scope,
    // as z3 decides a check made before any (push) by a solver much faster on some constraints,
    // as products, than the incremental one it uses after, and the check that follows can be
    // long; for a phase over a kept base, only if its hard constraints are slow
    std::iostream& os = sess.os();
    level0Rebuilt(sess, rebuild);
    for (const std::string& def : lift.defs) os << def;
    for (const std::string& kept : lift.asserts) os << "(assert (= #b1 " << kept << "))\n";
    // The sums drawn first and accepted, of this attempt (see prePinSums)
    for (const std::string& pin : m_prePinAsserts) os << "(assert " << pin << ")\n";
}

void VlRandomizerState::warnUndecided(VlSolverSession& sess, uint32_t id, bool drop)
    VL_REQUIRES(sess.m_mutex) {
    const SoftSite& site = softSite(id);
    warnSite(sess, site.filename, site.linenum, site.column,
             site.pick ? distCutMsg
             : drop    ? "Solver took too long deciding this soft constraint, so randomize() "
                         "dropped it, which IEEE 1800-2023 18.5.13 drops only if it conflicts; "
                         "warned once per constraint."
                       : "Solver took too long deciding this soft constraint, so randomize() "
                         "returns 0, as +verilator+solver+soft+fail selects; warned once per "
                         "constraint.");
}

void VlRandomizerState::warnSite(VlSolverSession& sess, const char* filename, uint32_t linenum,
                                 uint32_t column, const char* msg) VL_REQUIRES(sess.m_mutex) {
    const std::string where
        = std::string{filename} + ':' + std::to_string(linenum) + ':' + std::to_string(column);
    if (sess.m_siteWarned.insert(where).second) VL_WARN_MT(filename, linenum, "randomize", msg);
}

bool VlRandomizerState::softsHold(VlSolverSession& sess,
                                  const std::vector<const std::string*>& softps,
                                  const std::vector<size_t>& idxs, std::vector<bool>& holdsr)
    VL_REQUIRES(sess.m_mutex) {
    std::iostream& os = sess.os();
    // Each soft is a one-bit term, all readValues reads of a term
    const std::vector<PinTerm> terms(idxs.size(), PinTerm{nullptr, 0, 0, 1, 0});
    os << "(get-value (";
    for (const size_t i : idxs) os << *softps[i] << ' ';
    os << "))\n";
    std::vector<std::string> values;
    values.reserve(idxs.size());
    std::string error;
    if (!readValues(sess, terms, values, &error)) {
        if (!error.empty()) warnSoftValuesReply(error);
        return false;
    }
    holdsr.clear();
    holdsr.reserve(values.size());
    for (const std::string& value : values) holdsr.push_back(value == "#b1");
    return true;
}

VlSolverStatus VlRandomizerState::dropConflicting(VlSolverSession& sess,
                                                  std::vector<const std::string*>& softps,
                                                  size_t done, bool& allHoldr)
    VL_REQUIRES(sess.m_mutex) {
    // The model of the last check satisfies the constraints and the softs kept, so it
    // witnesses that the softs left that it satisfies fit with them. If none of the others
    // can hold with the constraints and the softs kept, each conflicts with any softs kept
    // from now on, as they only grow: the relaxation would drop each whatever its priority,
    // and as none of them is kept, none decides another, so they are dropped now. If none
    // of the others was set aside, all the softs left are kept, as the model satisfies them.
    // Each check that one of the others can hold sets aside those its model satisfies, and
    // the rest are tried again, while few are set aside. Many softs dropped so are of
    // variables the constraints fix: the picks of their dists.
    // Short of a check or a model that decides it, as with an unknown status or a reply read
    // whole but not understood, none is dropped, and the relaxation goes on as before; one cut
    // short by its limit returns unknown
    std::iostream& os = sess.os();
    allHoldr = false;
    std::vector<size_t> conflicts;
    {
        std::vector<size_t> left;
        left.reserve(softps.size() - done);
        for (size_t i = done; i < softps.size(); ++i) left.push_back(i);
        std::vector<bool> holds;
        if (!softsHold(sess, softps, left, holds)) {
            // Out of step with a reply not wholly read, the solver is replaced
            return sess.failed() ? VlSolverStatus::FAIL : VlSolverStatus::SAT;
        }
        for (size_t k = 0; k < left.size(); ++k) {
            if (!holds[k]) conflicts.push_back(left[k]);
        }
    }
    const size_t fitMax = conflicts.size() / softModelFitShare;
    size_t fit = 0;
    for (int round = 0; !conflicts.empty(); ++round) {
        if (round == softModelRounds || fit > fitMax) return VlSolverStatus::SAT;
        os << "(push 1)\n(assert (or false";
        for (const size_t i : conflicts) os << " (= #b1 " << *softps[i] << ')';
        os << "))\n(check-sat)\n";
        const VlSolverStatus status = sess.readStatus();
        if (status == VlSolverStatus::FAIL) return status;
        // Cut short, the session is built again (see relaxSoftConstraints)
        if (status == VlSolverStatus::UNKNOWN && sess.limited()) return status;
        std::vector<bool> holds;
        const bool readOk
            = status == VlSolverStatus::SAT && softsHold(sess, softps, conflicts, holds);
        if (sess.failed()) return VlSolverStatus::FAIL;
        os << "(pop 1)\n";
        if (status == VlSolverStatus::UNSAT) break;
        if (!readOk) return VlSolverStatus::SAT;
        std::vector<size_t> still;
        still.reserve(conflicts.size());
        for (size_t k = 0; k < conflicts.size(); ++k) {
            if (!holds[k]) still.push_back(conflicts[k]);
        }
        // A model of the check satisfies one of them at least
        if (still.size() == conflicts.size()) return VlSolverStatus::SAT;
        fit += conflicts.size() - still.size();
        conflicts.swap(still);
    }
    allHoldr = fit == 0;
    // Drop them, keeping the order of the others
    size_t to = done;
    size_t c = 0;
    for (size_t i = done; i < softps.size(); ++i) {
        if (c < conflicts.size() && conflicts[c] == i) {
            ++c;
        } else {
            softps[to++] = softps[i];
        }
    }
    softps.resize(to);
    return VlSolverStatus::SAT;
}

// Every complete run of digits in the reply, in order
static std::vector<int> scanIntRuns(const std::string& reply) {
    std::vector<int> idxs;
    std::string num;
    for (const char c : reply) {
        // Cap the run so a garbled reply cannot overflow std::stoi
        if (std::isdigit(static_cast<unsigned char>(c)) && num.size() < 9) {
            num += c;
        } else if (!num.empty()) {
            idxs.push_back(std::stoi(num));
            num.clear();
        }
    }
    if (!num.empty()) idxs.push_back(std::stoi(num));
    return idxs;
}

std::vector<int> VlRandomizerState::readUnsatAssumptions(VlSolverSession& sess)
    VL_REQUIRES(sess.m_mutex) {
    sess.os() << "(get-unsat-assumptions)\n";
    std::string reply;
    if (!sess.readSExpr(reply)) return {};
    if (isSolverError(reply)) {
        sess.warnReply(reply);
        return {};
    }
    // The response lists only the "__Va<N>" or "__Vr<N>" literals assumed; collect each full
    // integer run.
    return scanIntRuns(reply);
}

// Whether this solve grew an array it resizes so much that the constraints might leave its size
// unbounded above, whether or not that is over randArrayMax()
bool VlRandomizerState::sizeMaybeUnbounded() const {
    constexpr IData large = 1024;
    const IData limit
        = std::min(large, static_cast<IData>(Verilated::threadContextp()->randArrayMax()));
    for (const auto& start : m_sizeStarts) {
        const IData size = *static_cast<const IData*>(m_vars.at(start.first)->datap(0));
        if (size > limit && size > start.second) return true;
    }
    return false;
}

// A size the constraints in force leave unbounded above, as one read only in an implication
// antecedent ('q.size() > 0 -> ...') or bounded from below alone ('q.size() > q[i]'), takes
// what the sampling picks of its 31 bits: billions of elements, over randArrayMax(), so
// randomize() failed. IEEE 1800-2023 18.4 leaves that size to the implementation: when a solve
// gives a size over the limit, it is solved again. The sizes the constraints let be over the
// limit are first kept within it together, so that keeping one does not push another over it;
// then each keeps the size its array had (its size variable's value before), if the
// constraints allow it, else takes the least size they allow. A solve growing an array beyond
// a small size is solved again too, as about one in 2,000 such sizes is within the limit but
// 100,000s of elements; see sizeMaybeUnbounded. A solve giving only small sizes is as before: a
// check before it would change how the solver answers the spreading. In a session with the
// constraints asserted and the softs relaxed, asserts the sizes chosen, and gives boundedr
// uniqueExprs and them if any, for a solve that asserts the constraints again; false if the solver
// failed.
bool VlRandomizerState::boundSizes(VlSolverSession& sess,
                                   const std::vector<std::string>& uniqueExprs,
                                   std::vector<std::string>& boundedr, RelaxLift& lift,
                                   const std::function<void()>& rebuild)
    VL_REQUIRES(sess.m_mutex) {
    boundedr.clear();
    m_sizeRanges.clear();
    if (!m_keepSizes) return true;
    // In name order, so the solver is given the same text from run to run
    const std::map<std::string, IData> sizes{m_sizeStarts.begin(), m_sizeStarts.end()};
    if (sizes.empty()) return true;
    const int bounded = relaxedChecks(sess, lift);  // Checks follow
    const IData limit = static_cast<IData>(Verilated::threadContextp()->randArrayMax());
    std::iostream& os = sess.os();
    const auto hex = [](IData value) {
        std::ostringstream s;
        s << "#x" << std::hex << std::setw(8) << std::setfill('0') << value;
        return s.str();
    };
    int lits = 0;
    // Whether the constraints allow 'expr' to hold
    const auto allows = [&](const std::string& expr) VL_REQUIRES(sess.m_mutex) {
        // None after a check cut short, of which the session answers none (see below)
        if (sess.cut()) return VlSolverStatus::UNKNOWN;
        os << "(declare-fun __Vsz" << lits << " () Bool)\n";
        os << "(assert (= __Vsz" << lits << ' ' << expr << "))\n";
        os << "(check-sat-assuming (__Vsz" << lits++ << "))\n";
        return sess.readStatus();
    };
    // The sizes chosen, asserted, also for a solve that asserts the constraints again
    std::vector<std::string> pins;
    const auto pin = [&](const std::string& expr) VL_REQUIRES(sess.m_mutex) {
        os << "(assert " << expr << ")\n";
        pins.push_back("(__Vbv " + expr + ')');
    };
    std::string anyOver = "(or false";
    for (const auto& size : sizes) anyOver += " (bvugt " + size.first + ' ' + hex(limit) + ')';
    anyOver += ')';
    VlSolverStatus status = allows(anyOver);
    // The sizes that can be over the limit
    std::vector<std::pair<std::string, IData>> overs;
    for (const auto& size : sizes) {
        if (status != VlSolverStatus::SAT) break;
        if (sizes.size() > 1) status = allows("(bvugt " + size.first + ' ' + hex(limit) + ')');
        if (status == VlSolverStatus::SAT) overs.push_back(size);
        if (status == VlSolverStatus::UNSAT) status = VlSolverStatus::SAT;
    }
    // If the constraints bound all sizes, those the first solve gave are kept, as solving them
    // again only where one is large would make large ones rarer
    if (status == VlSolverStatus::UNSAT && overs.empty()) {
        for (const auto& size : sizes) {
            const IData solved = *static_cast<const IData*>(m_vars.at(size.first)->datap(0));
            pin("(= " + size.first + ' ' + hex(solved) + ')');
        }
    }
    // Within the limit together, if the constraints allow it; else one of them is over the
    // limit in every solution, which array_size_ok() reports
    std::string allWithin = "(and true";
    for (const auto& size : overs) allWithin += " (bvule " + size.first + ' ' + hex(limit) + ')';
    allWithin += ')';
    if (status == VlSolverStatus::SAT && overs.size() > 1) status = allows(allWithin);
    if (status == VlSolverStatus::SAT && overs.size() > 1) pin(allWithin);
    if (status == VlSolverStatus::UNSAT) status = VlSolverStatus::SAT;
    // Within the limit together, those the constraints bound below it, as by their sum, are
    // spread within the range they then have, see spreadTerms; the others keep their size if
    // the constraints allow it, else take the least they allow
    std::vector<std::string> ranged;
    if (overs.size() > 1) {
        for (auto it = overs.begin(); it != overs.end() && status == VlSolverStatus::SAT;) {
            status = allows("(bvuge " + it->first + ' ' + hex(limit) + ')');
            if (status == VlSolverStatus::UNSAT) {
                status = VlSolverStatus::SAT;
                ranged.push_back(it->first);
                it = overs.erase(it);
            } else {
                ++it;
            }
        }
    }
    // Into valuer, the least, else the most, value of name the constraints allow, if one is
    // within the limit: found by doubling a bound from 0 till the constraints allow it, else
    // no longer allow it, then by bisection, so in checks of the order of the value's bits
    const auto bound
        = [&](const std::string& name, bool most, IData& valuer) VL_REQUIRES(sess.m_mutex) {
              const std::string op = most ? "(bvuge " : "(bvule ";
              // The values from lo to hi hold the bound
              IData lo = 0;
              IData hi = 0;
              for (IData step = most ? 1 : 0;; step = step * 2 + !most) {
                  if (step >= limit || step > limit / 2) step = limit;
                  status = allows(op + name + ' ' + hex(step) + ')');
                  if (status == VlSolverStatus::UNSAT) {
                      status = VlSolverStatus::SAT;
                      if (most) {
                          hi = step - 1;
                          break;
                      }
                      lo = step + 1;
                  } else if (status != VlSolverStatus::SAT) {
                      return;
                  } else if (!most) {
                      hi = step;
                      break;
                  } else {
                      lo = step;
                  }
                  if (step == limit) {
                      hi = limit;
                      break;
                  }
              }
              while (lo < hi && status == VlSolverStatus::SAT) {
                  const IData mid = most ? hi - (hi - lo) / 2 : lo + (hi - lo) / 2;
                  status = allows(op + name + ' ' + hex(mid) + ')');
                  if (status == VlSolverStatus::SAT) {
                      (most ? lo : hi) = mid;
                  } else if (status == VlSolverStatus::UNSAT) {
                      most ? (hi = mid - 1) : (lo = mid + 1);
                      status = VlSolverStatus::SAT;
                  }
              }
              valuer = lo;
          };
    for (const auto& size : overs) {
        if (status != VlSolverStatus::SAT) break;
        const std::string& name = size.first;
        const IData start = size.second;
        std::string value = hex(start);
        status = start <= limit ? allows("(= " + name + ' ' + value + ')') : VlSolverStatus::UNSAT;
        if (status != VlSolverStatus::SAT && status != VlSolverStatus::UNSAT) break;
        if (status == VlSolverStatus::UNSAT) {
            // The least size allowed, if one is within the limit; else the size solved is
            // over it, which array_size_ok() reports
            status = allows("(bvule " + name + ' ' + hex(limit) + ')');
            if (status == VlSolverStatus::UNSAT) {
                status = VlSolverStatus::SAT;
                continue;
            }
            IData least = 0;
            bound(name, false, least);
            if (status != VlSolverStatus::SAT) break;
            value = hex(least);
        }
        pin("(= " + name + ' ' + value + ')');
    }
    for (const std::string& name : ranged) {
        FastRange range{0, 0, 1, 1};
        IData least = 0;
        IData most = 0;
        bound(name, false, least);
        bound(name, true, most);
        if (status != VlSolverStatus::SAT) break;
        range.lo = least;
        range.hi = most;
        m_sizeRanges.emplace(name, range);
    }
    if (relaxedEnd(sess, lift, bounded, status)) {
        // Cut short, after a relaxation of slow hard constraints: chosen again, without a
        // limit, in the session built again at level 0, as a model over the limit shows no
        // size fails to fit it
        unlimitedLevel0(sess, lift, rebuild);
        return boundSizes(sess, uniqueExprs, boundedr, lift, rebuild);
    }
    if (status != VlSolverStatus::SAT && status != VlSolverStatus::UNSAT) return false;
    if (!pins.empty()) {
        boundedr = uniqueExprs;
        boundedr.insert(boundedr.end(), pins.begin(), pins.end());
        // Asserted again by a session built again for the solve's check (see checkLevel0)
        lift.asserts.insert(lift.asserts.end(), pins.begin(), pins.end());
    }
    return true;
}

// Re-solve with named asserts so an unsat core can name the failing constraints
bool VlRandomizerState::exclude_sizes() {
    std::ostringstream os;
    os << "(__Vbv (not (and true";
    // In name order, so the solver is given the same text from run to run
    for (const std::string& name : std::set<std::string>{m_sizeVars.begin(), m_sizeVars.end()}) {
        const auto it = m_vars.find(name);
        if (it == m_vars.end() || it->second->width() > VL_IDATASIZE) continue;
        const IData value = *static_cast<const IData*>(it->second->datap(0));
        os << " (= " << name << " #x" << std::hex << std::setw(8) << std::setfill('0') << value
           << std::dec << ")";
    }
    os << ")))";
    m_sizeExclusions.push_back(os.str());
    return true;
}

bool VlRandomizerState::report_unsat() {
    VlSolverSession& sess = s_solverSession;
    const VerilatedLockGuard lock{sess.m_mutex};
    std::vector<std::string> uniqueExprs = buildUniqueExprs(nullptr);
    addAliasExprs(uniqueExprs);
    uniqueExprs.insert(uniqueExprs.end(), m_sizeExclusions.begin(), m_sizeExclusions.end());
    // Like a solve, in a transaction, so the next solve starts afresh
    VlSolverTxn txn{sess};
    if (txn.ok()) reportUnsatSetup(sess, uniqueExprs);
    return true;
}

bool VlRandomizerState::report_retry_failure() {
    VlSolverSession& sess = s_solverSession;
    const VerilatedLockGuard lock{sess.m_mutex};
    std::vector<std::string> uniqueExprs = buildUniqueExprs(nullptr);
    addAliasExprs(uniqueExprs);
    uniqueExprs.insert(uniqueExprs.end(), m_sizeExclusions.begin(), m_sizeExclusions.end());
    // Like a solve, in a transaction, so the next solve starts afresh
    bool reported = false;
    {
        VlSolverTxn txn{sess};
        if (txn.ok()) reported = reportUnsatSetup(sess, uniqueExprs);
    }
    if (!reported && Verilated::threadContextp()->warnUnsatConstr()) {
        VL_WARN_MT("", 0, "",
                   "UNSATCONSTR: randomize() failed after trying sizes whose unsatisfied "
                   "constraints were not reported.");
    }
    return true;
}

bool VlRandomizerState::reportUnsatSetup(VlSolverSession& sess,
                                         const std::vector<std::string>& uniqueExprs)
    VL_REQUIRES(sess.m_mutex) {
    std::iostream& os = sess.os();
    sess.leaveBase();
    os << "(set-option :produce-unsat-cores true)\n";
    const bool constArrays
        = constraintsUseConstArray(m_constraints) || tablesNeed(TABLE_CONST_ARRAY);
    emitSetLogic(os, constArrays ? "ALL" : "QF_ABV", constArrays);
    emitDefines(os);
    // Whole, so the core names the bounds, which the narrower declarations would also hold
    emitDeclares(os, false, true);
    emitAsserts(os, uniqueExprs, true);
    os << "(check-sat)\n";
    if (sess.readStatus() != VlSolverStatus::UNSAT) return false;
    reportUnsatCore(sess);
    return true;
}

void VlRandomizerState::reportUnsatCore(VlSolverSession& sess) VL_REQUIRES(sess.m_mutex) {
    sess.os() << "(get-unsat-core)\n";
    std::string reply;
    if (!sess.readSExpr(reply)) return;
    if (isSolverError(reply)) {
        sess.warnReply(reply);
        return;
    }
    const std::vector<int> numbers = scanIntRuns(reply);
    // The copies of one constraint item, as for the elements of a foreach, are reported once,
    // and an implicit constraint (of column 0, as that an array size is not negative) only
    // for a source no item of which is reported
    std::set<std::pair<std::string, uint32_t>> items;  // Reported, by source and column
    std::set<std::string> sources;  // Reported
    for (const bool implicit : {false, true}) {
        for (const int n : numbers) {
            const size_t index = static_cast<size_t>(n);
            const bool hasSource = index < m_constraints_line.size();
            if (!hasSource || (m_constraintsColumn[index] == 0) != implicit) continue;
            const std::string& source = m_constraints_line[index];
            const bool first = implicit ? sources.insert(source).second
                                        : items.emplace(source, m_constraintsColumn[index]).second;
            if (!first) continue;
            sources.insert(source);
            warnUnsatConstraint(index);
        }
    }
}

// The number of values of ranges in key order, overlapping or not, but at most cap
static uint64_t uniqueCount(const std::vector<std::pair<uint64_t, uint64_t>>& ranges,
                            uint64_t cap) {
    uint64_t count = 0;
    uint64_t from = 0;  // Least key not counted
    for (size_t i = 0; i < ranges.size(); ++i) {
        if (count >= cap) return cap;
        if (ranges[i].second < from) continue;
        const uint64_t lo = std::max(ranges[i].first, from);
        if (ranges[i].second - lo >= cap - count - 1) return cap;
        count += ranges[i].second - lo + 1;
        if (ranges[i].second == std::numeric_limits<uint64_t>::max()) break;
        from = ranges[i].second + 1;
    }
    return count;
}

bool VlRandomizerState::uniqueAllowed(const std::vector<std::string>& names,
                                      std::vector<UniqueRanges>& allowedr) const {
    const UniqueDomain* firstp = nullptr;
    for (const std::string& name : names) {
        const auto domainsIt = m_uniqueDomains.find(name);
        if (domainsIt == m_uniqueDomains.end() || !m_vars.count(name)) return false;
        UniqueRanges allowed = domainsIt->second.front().ranges;
        for (const UniqueDomain& domain : domainsIt->second) {
            if (!firstp) firstp = &domain;
            // IEEE 1800-2023 18.5.4 requires the members be of equivalent types
            if (domain.width != firstp->width || domain.isSigned != firstp->isSigned) {
                return false;  // LCOV_EXCL_LINE
            }
            // Both in key order: keep what both allow
            UniqueRanges both;
            size_t i = 0;
            size_t j = 0;
            while (i < allowed.size() && j < domain.ranges.size()) {
                const uint64_t lo = std::max(allowed[i].first, domain.ranges[j].first);
                const uint64_t hi = std::min(allowed[i].second, domain.ranges[j].second);
                if (lo <= hi) both.emplace_back(lo, hi);
                if (allowed[i].second < domain.ranges[j].second) {
                    ++i;
                } else {
                    ++j;
                }
            }
            allowed = std::move(both);
        }
        allowedr.push_back(std::move(allowed));
    }
    return true;
}

// Whether the uniqueness group key, of elements elements, has domains allowing every element of
// each of its arrays the same values, see uniqueAllowed, and no more than twice as many values
// as elements, a pigeonhole a solver takes long on whatever their width
bool VlRandomizerState::uniqueNearlyFull(uint32_t key, uint64_t elements) const {
    const std::unordered_set<std::string>& group = m_uniqueArrays.at(key);
    std::vector<std::string> names{group.begin(), group.end()};
    std::sort(names.begin(), names.end());
    std::vector<UniqueRanges> allowed;
    if (!uniqueAllowed(names, allowed)
        || std::any_of(allowed.begin(), allowed.end(),
                       [&](const UniqueRanges& r) { return r != allowed.front(); })) {
        return false;
    }
    UniqueRanges values = allowed.front();
    std::sort(values.begin(), values.end());
    return uniqueCount(values, 2 * elements + 1) <= 2 * elements;
}

// The uniqueness groups a soft constraint, or a dist drawing its value, could prefer other values
// for (IEEE 1800-2023 18.5.13, 18.5.3): those of its component, see buildComponents, where
// pins on the values of a group could leave it unsatisfiable, or its value less likely. A dist
// is of the components of every variable its term names.
std::unordered_set<uint32_t> VlRandomizerState::preferredGroups() {
    std::unordered_set<uint32_t> keys;
    const bool dists = distDraws();
    if (m_uniqueArrays.empty() || (m_softConstraints.empty() && !dists)) return keys;
    buildComponents();
    std::unordered_set<size_t> components;
    for (const std::string& name : m_softVarNames) components.insert(componentOf(name));
    if (dists) {
        const std::unordered_set<uint32_t> softIds{m_softIds.begin(), m_softIds.end()};
        for (DistSite& site : m_dists) {
            if (site.soft && !softIds.count(site.softId)) continue;
            // Of each variable its term names, as an expression may name several, found once
            // as it is registered, not again in each solve
            if (!site.varNamesFound) {
                site.varNames = distVarNames(site.target);
                site.varNamesFound = true;
            }
            for (const std::string& name : site.varNames) components.insert(componentOf(name));
        }
    }
    for (const auto& group : m_uniqueArrays) {
        if (std::any_of(group.second.begin(), group.second.end(), [&](const std::string& name) {
                return components.count(componentOf(name)) != 0;
            })) {
            keys.insert(group.first);
        }
    }
    return keys;
}

// Pin the elements of each lazily solved uniqueness group to distinct values drawn uniformly
// from those the domains of the group allow every element alike, see uniqueDomainsUnsat: a
// solve with the pins and without the group's 'distinct' then satisfies it by construction,
// where a solver takes very long on the 'distinct' of a group of nearly as many elements as
// values (a pigeonhole). A group of signed elements, without such domains, or with an array of
// another group, or one of preferred, is not drawn, but refined, see refineUnique. Returns the
// pins added to exprsr.
size_t VlRandomizerState::drawUnique(VlRNG& rngr,
                                     const std::vector<std::pair<uint32_t, uint64_t>>& lazy,
                                     const std::unordered_set<uint32_t>& preferred,
                                     std::vector<std::string>& exprsr) const {
    const auto arrVarsp = std::make_shared<const ArrayInfoMap>(m_arr_vars);
    // The arrays of more than one group
    std::unordered_set<std::string> shared;
    {
        std::unordered_set<std::string> seen;
        for (const auto& lazyGroup : lazy) {
            for (const std::string& name : m_uniqueArrays.at(lazyGroup.first)) {
                if (!seen.insert(name).second) shared.insert(name);
            }
        }
    }
    // Of each group, the values in disjoint ranges, their number, and the elements
    struct Draw final {
        UniqueRanges values;
        uint64_t count;
        std::vector<std::pair<const VlRandomVar*, int>> elements;
    };
    std::vector<Draw> draws;
    for (const auto& lazyGroup : lazy) {
        if (preferred.count(lazyGroup.first)) continue;
        const std::unordered_set<std::string>& group = m_uniqueArrays.at(lazyGroup.first);
        std::vector<std::string> names{group.begin(), group.end()};
        std::sort(names.begin(), names.end());
        std::vector<UniqueRanges> allowed;
        if (!uniqueAllowed(names, allowed)) continue;
        const UniqueDomain& domain = m_uniqueDomains.at(names.front()).front();
        if (domain.isSigned || domain.width > VL_QUADSIZE
            || std::any_of(allowed.begin(), allowed.end(),
                           [&](const UniqueRanges& r) { return r != allowed.front(); })
            || std::any_of(names.begin(), names.end(),
                           [&](const std::string& name) { return shared.count(name); })) {
            continue;
        }
        Draw draw;
        // Ordered, disjoint and apart, as the compiler unites the ranges of a domain (see
        // UniqueDomainBuilder::unite), and uniqueAllowed intersects such ones
        draw.values = allowed.front();
        for (size_t i = 1; i < draw.values.size(); ++i) {
            // LCOV_EXCL_START
            if (VL_UNCOVERABLE(draw.values[i - 1].second == std::numeric_limits<uint64_t>::max()
                               || draw.values[i].first <= draw.values[i - 1].second + 1)) {
                VL_FATAL_MT(__FILE__, __LINE__, "randomize",
                            "Internal: Ranges of a uniqueness domain not ordered and apart");
            }
            // LCOV_EXCL_STOP
        }
        bool widths = true;  // The elements are of the domain's width
        for (const std::string& name : names) {
            const VlRandomVar& var = *m_vars.at(name);
            if (var.width() != domain.width) widths = false;
            var.setArrayInfo(arrVarsp);
            const int count = var.countMatchingElements(*arrVarsp, name);
            for (int j = 0; j < count; ++j) draw.elements.emplace_back(&var, j);
        }
        draw.count = uniqueCount(draw.values, std::numeric_limits<uint64_t>::max());
        if (widths && draw.count >= draw.elements.size()) draws.push_back(std::move(draw));
    }
    const size_t start = exprsr.size();
    for (const Draw& draw : draws) {
        // Distinct indices of the values, uniform: a partial shuffle of all of few values,
        // else draws again of an index drawn already
        const size_t elements = draw.elements.size();
        std::vector<uint64_t> picks;
        picks.reserve(elements);
        if (draw.count <= 4 * elements) {
            std::vector<uint64_t> all(draw.count);
            for (uint64_t i = 0; i < draw.count; ++i) all[i] = i;
            for (size_t i = 0; i < elements; ++i) {
                std::swap(all[i], all[i + vl_fastBelow(rngr, draw.count - i)]);
                picks.push_back(all[i]);
            }
        } else {
            std::unordered_set<uint64_t> taken;
            while (picks.size() < elements) {
                const uint64_t pick = vl_fastBelow(rngr, draw.count);
                if (taken.insert(pick).second) picks.push_back(pick);
            }
        }
        for (size_t i = 0; i < elements; ++i) {
            uint64_t index = picks[i];
            uint64_t value = 0;
            for (const auto& range : draw.values) {
                if (index <= range.second - range.first) {
                    value = range.first + index;
                    break;
                }
                index -= range.second - range.first + 1;
            }
            const VlRandomVar& var = *draw.elements[i].first;
            const std::string& term = var.elementTerm(draw.elements[i].second);
            std::string pin;
            pin.reserve(term.size() + var.width() + 16);
            pin += "(__Vbv (= ";
            pin += term;
            pin += " #b";
            for (int b = var.width() - 1; b >= 0; --b) pin += (value >> b) & 1 ? '1' : '0';
            pin += "))";
            exprsr.push_back(std::move(pin));
        }
    }
    return exprsr.size() - start;
}

void VlRandomizerState::buildComponents() {
    // Union-find of the variables, numbered in the order they are first named; a root is the
    // least number of its set
    m_components.clear();
    std::vector<size_t> parent;
    const auto find = [&](size_t node) {
        while (parent[node] != node) {
            parent[node] = parent[parent[node]];
            node = parent[node];
        }
        return node;
    };
    // The root of the variables named since the last constraint started, see name()
    size_t first = noComponent;
    const auto name = [&](const std::string& varName) {
        const auto pair = m_components.emplace(varName, parent.size());
        if (pair.second) parent.push_back(pair.first->second);
        const size_t root = find(pair.first->second);
        if (first == noComponent) {
            first = root;
        } else if (root != first) {
            parent[std::max(root, first)] = std::min(root, first);
            first = std::min(root, first);
        }
    };
    size_t start = 0;
    for (const size_t end : m_constraintVarEnds) {
        first = noComponent;
        for (size_t i = start; i < end; ++i) name(m_constraintVarNames[i]);
        start = end;
    }
    const auto nameEach
        = [&](const std::vector<std::string>& names, const std::vector<size_t>& ends) {
              size_t from = 0;
              for (const size_t end : ends) {
                  first = noComponent;
                  for (size_t i = from; i < end; ++i) name(names[i]);
                  from = end;
              }
          };
    nameEach(m_softVarNames, m_softVarEnds);
    nameEach(m_distPickVarNames, m_distPickVarEnds);
    for (const DistSite& site : m_dists) {
        std::vector<std::string> indices;
        const std::string varName = termVarName(site.target, indices);
        first = noComponent;
        if (!varName.empty()) name(varName);
    }
    for (const auto& group : m_uniqueArrays) {
        // Sorted, so the numbers do not depend on the order of the set
        std::vector<std::string> names{group.second.begin(), group.second.end()};
        std::sort(names.begin(), names.end());
        first = noComponent;
        for (const std::string& varName : names) name(varName);
    }
    for (const auto& pair : m_solveBefore) {
        first = noComponent;
        name(pair.first.name);
        name(pair.second.name);
    }
    for (auto& entry : m_components) entry.second = find(entry.second);
}

// Whether a uniqueness group of whole arrays has more elements than values for them, as a
// whole or in one of its arrays, warning of the constraints limiting the values. An array's
// elements may take the values all its unique_domain() constraints allow, the group's those
// of any of its arrays. A group with an array of no such constraint, or of elements of another
// width or signedness, is left to the solver, as are all other ways of too few values for
// distinct elements, which a solver can take very long to prove (a pigeonhole problem).
bool VlRandomizerState::uniqueDomainsUnsat() const {
    for (const auto& group : m_uniqueArrays) {
        std::vector<std::string> names{group.second.begin(), group.second.end()};
        std::sort(names.begin(), names.end());  // Warnings in a set order
        std::vector<UniqueRanges> allowed;
        if (!uniqueAllowed(names, allowed)) continue;
        UniqueRanges values;  // Of the group
        uint64_t elements = 0;
        bool fewer = false;
        for (size_t i = 0; i < names.size(); ++i) {
            const uint64_t arrayElements
                = m_vars.at(names[i])->countMatchingElements(m_arr_vars, names[i]);
            if (uniqueCount(allowed[i], arrayElements) < arrayElements) fewer = true;
            values.insert(values.end(), allowed[i].begin(), allowed[i].end());
            elements += arrayElements;
        }
        std::sort(values.begin(), values.end());
        if (!fewer && uniqueCount(values, elements) == elements) continue;
        for (const std::string& name : names) {
            // The constraint of an array with no elements registered none to name
            if (!m_vars.at(name)->countMatchingElements(m_arr_vars, name)) continue;
            for (const UniqueDomain& domain : m_uniqueDomains.at(name)) {
                warnUnsatConstraint(domain.constraint);
            }
        }
        return true;
    }
    return false;
}

// In the solve of the array sizes, a uniqueness group whose arrays each have values for them
// from hard constraints, see uniqueDomainsUnsat, gets sizes for no more elements than values:
// each array alone and all together. Picked larger, the final solve would fail, and could take
// very long to (a pigeonhole problem).
void VlRandomizerState::addUniqueSizeBounds(std::vector<std::string>& exprs) const {
    static constexpr uint64_t sumCap = 1ULL << 62;  // Values a 64-bit sum of sizes compares to
    for (const auto& group : m_uniqueArrays) {
        std::vector<std::string> names{group.second.begin(), group.second.end()};
        std::sort(names.begin(), names.end());  // Assertions in a set order
        std::vector<UniqueRanges> allowed;
        if (!uniqueAllowed(names, allowed)) continue;
        UniqueRanges values;  // Of the group
        std::string sum;  // Of the group's elements, 64 bits
        bool sized = false;
        for (size_t i = 0; i < names.size(); ++i) {
            values.insert(values.end(), allowed[i].begin(), allowed[i].end());
            const std::string sizeName = "__V" + names[i] + "_size";
            const auto sizeIt = m_vars.find(sizeName);
            std::string term;
            if (sizeIt == m_vars.end()) {
                term = "(_ bv"
                       + std::to_string(
                           m_vars.at(names[i])->countMatchingElements(m_arr_vars, names[i]))
                       + " 64)";
            } else {
                sized = true;
                const uint32_t width = sizeIt->second->width();  // Of an int size, 32
                const uint64_t count = uniqueCount(allowed[i], 1ULL << (width - 1));
                if (count < (1ULL << (width - 1))) {
                    exprs.push_back("(ite (bvule " + sizeName + " (_ bv" + std::to_string(count)
                                    + " " + std::to_string(width) + ")) #b1 #b0)");
                }
                term = "((_ zero_extend " + std::to_string(64 - width) + ") " + sizeName + ")";
            }
            sum = sum.empty() ? term : "(bvadd " + sum + " " + term + ")";
        }
        if (!sized || names.size() < 2) continue;
        std::sort(values.begin(), values.end());
        const uint64_t count = uniqueCount(values, sumCap);
        if (count < sumCap) {
            exprs.push_back("(ite (bvule " + sum + " (_ bv" + std::to_string(count)
                            + " 64)) #b1 #b0)");
        }
    }
}

// Warn that constraint n is not satisfied, with its source
void VlRandomizerState::warnUnsatConstraint(size_t n) const {
    if (!Verilated::threadContextp()->warnUnsatConstr() || n >= m_constraints_line.size()) return;
    const std::string& constraint_info = m_constraints_line[n];
    // Parse "filename:linenum   source" format, parts optional
    std::string filename;
    int linenum = 0;
    std::string source = constraint_info;
    const size_t colon_pos = constraint_info.find(':');
    if (colon_pos != std::string::npos) {
        filename = constraint_info.substr(0, colon_pos);
        const size_t space_pos = constraint_info.find("   ", colon_pos);
        const size_t num_end = space_pos == std::string::npos ? constraint_info.size() : space_pos;
        linenum
            = std::atoi(constraint_info.substr(colon_pos + 1, num_end - colon_pos - 1).c_str());
        source = space_pos == std::string::npos ? "" : constraint_info.substr(space_pos + 3);
    }
    std::string msg = "UNSATCONSTR: Unsatisfied constraint";
    const size_t start = source.find_first_not_of(" \t");
    if (start != std::string::npos) msg += ": '" + source.substr(start) + "'";
    VL_WARN_MT(filename.c_str(), linenum, "", msg.c_str());
}

// Whether an array of dimensions, of an element registered of it, is read whole: of one or two
// dimensions of indices of at most 32 bits
static bool wholeRead(const ArrayInfo& info, int dimensions) {
    const std::vector<size_t>& widths = info.m_idxWidths;
    return (dimensions == 1 || dimensions == 2) && widths.size() == static_cast<size_t>(dimensions)
           && std::all_of(widths.begin(), widths.end(),
                          [](size_t width) { return width <= VL_IDATASIZE; });
}

bool VlRandomizerState::applyModel(VlSolverSession& sess) VL_REQUIRES(sess.m_mutex) {
    // Only a model read and written counts, not one the solver answered unreadably
    const bool written = applyModelImp(sess);
    m_modelWrites += written;
    return written;
}

bool VlRandomizerState::applyModelImp(VlSolverSession& sess) VL_REQUIRES(sess.m_mutex) {
    std::iostream& os = sess.os();
    // Writes the terms asking for the model's values, and returns how many variables and
    // elements they ask for. A large array of one dimension is asked whole, and one of two by
    // each of its arrays whole, into wholep if given: a solver can take time linear in the
    // array for each of its elements asked
    const auto emitTerms = [&](std::ostream& termsr, std::unordered_set<std::string>* wholep) {
        size_t requested = 0;
        // One copy of the elements registered, which all the arrays read
        std::shared_ptr<const ArrayInfoMap> arrVarsp;
        for (const auto& var : m_vars) {
            // The solve of the array sizes writes only the sizes (parseModel), so asks only them
            if (m_sizeSolve && !m_sizeVars.count(var.first)) continue;
            const VlRandomVar& varr = *var.second;
            if (varr.dimension() > 0) {
                if (!arrVarsp) arrVarsp = std::make_shared<const ArrayInfoMap>(m_arr_vars);
                varr.setArrayInfo(arrVarsp);
                const int count = varr.countMatchingElements(m_arr_vars, varr.name());
                requested += count;
                const auto firstIt = m_arr_vars.find({varr.name(), 0});
                // A scalar array has no solver array; see elemTerm
                if (wholep && count > modelWholeRead && varr.isArray() && !varr.scalar()
                    && firstIt != m_arr_vars.end()
                    && wholeRead(*firstIt->second, varr.dimension())) {
                    if (varr.dimension() == 1) {
                        wholep->insert(varr.name());
                        termsr << ' ' << varr.name();
                        continue;
                    }
                    // Each array of an array of arrays, as its elements first name it, if they
                    // are enough to be read so for less than by element, see
                    // modelByArraysTotal; the first of them is firstIt, so there is one
                    if (count >= modelByArraysTotal) {
                        std::vector<IData> outers;
                        std::unordered_map<IData, int> counts;
                        for (int k = 0;; ++k) {
                            const auto elemIt = m_arr_vars.find({varr.name(), k});
                            if (elemIt == m_arr_vars.end()) break;
                            const IData outer = elemIt->second->m_indices[0];
                            int& elements = counts[outer];
                            if (!elements) outers.push_back(outer);
                            ++elements;
                        }
                        if (std::all_of(counts.begin(), counts.end(),
                                        [](const std::pair<const IData, int>& entry) {
                                            return entry.second >= modelByArraysEach;
                                        })) {
                            wholep->insert(varr.name());
                            // The index of an array, in hex digits of its width
                            constexpr int bitsPerHexDigit = 4;
                            const size_t digits
                                = firstIt->second->m_idxWidths[0] / bitsPerHexDigit;
                            for (const IData outer : outers) {
                                termsr << " (select " << varr.name() << " #x" << std::hex
                                       << std::setw(digits) << std::setfill('0') << outer
                                       << std::dec << ')';
                            }
                            continue;
                        }
                    }
                }
            } else {
                ++requested;
            }
            varr.emitGetValue(termsr);
        }
        return requested;
    };
    // Sends a (get-value) of terms and reads its reply; false without one
    const auto ask = [&](const std::string& terms, std::string& replyr) VL_REQUIRES(sess.m_mutex) {
        os << "(get-value (" << terms << "))\n";
        return sess.readSExpr(replyr);
    };
    // Whether a reply is an error, warned of
    const auto rejected = [&](const std::string& reply) VL_REQUIRES(sess.m_mutex) {
        if (!isSolverError(reply)) return false;
        sess.warnReply(reply);
        return true;
    };
    std::unordered_set<std::string> whole;  // The arrays asked whole
    std::stringstream getValueStr;
    const size_t requested = emitTerms(getValueStr, &whole);
    if (getValueStr.str() == "") {
        // Mark as m_checkOnly to skip generation of any subsequent solver calls
        m_checkOnly = true;
        return true;
    }
    std::string reply;
    if (m_heldModelp) {
        // Held, not written, for a later parse, which cannot ask again: the arrays asked
        // whole, or by element if the solver rejects that
        HeldModel& held = *m_heldModelp;
        held.requested = requested;
        held.whole = whole;
        if (!ask(getValueStr.str(), held.reply)) return false;
        if (whole.empty() || !isSolverError(held.reply)) return !rejected(held.reply);
        held.whole.clear();
        std::stringstream elemStr;
        emitTerms(elemStr, nullptr);
        return ask(elemStr.str(), held.reply) && !rejected(held.reply);
    }
    if (!ask(getValueStr.str(), reply)) return false;
    // A solver may reject asking an array whole, or answer with a value of a form not read
    bool fallback = !whole.empty() && isSolverError(reply);
    if (!fallback) {
        if (rejected(reply)) return false;
        std::istringstream is{reply};
        const bool parsed = parseModel(is, requested, &whole, &fallback);
        if (!fallback) return parsed;
    }
    // Asked by element instead, nothing being written yet
    VL_DEBUG_IF(VL_DBG_MSGF("- randomize: array model read by element\n"););
    std::stringstream elemStr;
    emitTerms(elemStr, nullptr);
    if (!ask(elemStr.str(), reply) || rejected(reply)) return false;
    std::istringstream elemIs{reply};
    return parseModel(elemIs, requested);
}

const VlRandomVar* VlRandomizerState::sizeVarp(const VlRandomVar& varr) const {
    if (varr.dimension() != 1) return nullptr;
    // The name V3SolverSmt's sizeVarName() gives a random size; the two must agree, which
    // t_constraint_solve_before_array_pins checks
    const auto it = m_vars.find("__V" + varr.name() + "_size");
    return it == m_vars.end() ? nullptr : it->second.get();
}

// The element name, as ArrayInfo names it, that a select of varr with these index terms
// names, whichever literal notation the solver answered in: each index of up to 32 bits in
// decimal, a wider one in hex without leading zeros. False if they are not one index of
// each dimension's width; the element may still not be registered.
bool VlRandomizerState::elementName(const VlRandomVar& varr, std::vector<std::string> indices,
                                    std::string& elementr) const {
    // One index per dimension: neither a whole array nor a select of a scalar is an element
    if (indices.size() != static_cast<size_t>(varr.dimension())) return false;
    // An element is recorded with one index per dimension, but an array with no element has
    // no entry to name one, unless its size is random: then it is a queue or dynamic array,
    // indexed by 32 bits
    const auto infoIt = m_arr_vars.find(generateKey(varr.name(), 0));
    const bool sized = infoIt == m_arr_vars.end() && sizeVarp(varr);
    if (infoIt == m_arr_vars.end() && !sized) return false;
    elementr = varr.name();
    for (size_t i = 0; i < indices.size(); ++i) {
        const int width = sized ? 32 : static_cast<int>(infoIt->second->m_idxWidths[i]);
        smtIndexedToBinary(indices[i], width);
        const std::string& index = indices[i];
        // Of exactly the index's width, so no digit is dropped onto another element
        if (!validSMTNum(index) || smtNumWidth(index) != static_cast<size_t>(width)) return false;
        std::vector<EData> words(VL_WORDS_I(width), 0);
        parseSMTNum(width, WDataOutP::external(words.data()), index);
        if (width <= VL_IDATASIZE) {
            elementr += "[" + std::to_string(words[0]) + "]";
        } else {
            std::ostringstream hex;
            hex << std::hex;
            for (size_t w = words.size(); w > 0; --w) {
                hex << std::setw(8) << std::setfill('0') << words[w - 1];
            }
            std::string hexStr = hex.str();
            hexStr.erase(0, hexStr.find_first_not_of('0'));
            elementr += "[" + (hexStr.empty() ? "0" : hexStr) + "]";
        }
    }
    return true;
}

bool VlRandomizerState::parseModel(std::istream& is, size_t requested,
                                   const std::unordered_set<std::string>* wholep,
                                   bool* fallbackp) {
    // Quasi-parse S-expression of the form ((x #xVALUE) (y #bVALUE) (z #xVALUE))
    char c = 0;
    is >> c;  // The '(' opening the readSExpr-balanced reply
    // Stage writes; commit only after the whole reply parses so failure keeps prior values
    std::vector<std::tuple<const VlRandomVar*, std::string, std::string>> staged;
    // Every requested term must come back exactly once, whether or not it is written
    std::set<std::string> answered;
    // Array base name -> its registered elements by name, as the reply names them
    std::unordered_map<std::string, std::unordered_map<std::string, const ArrayInfo*>>
        elementsByName;
    // Array asked whole (see applyModel) -> its registered elements, by the index of their
    // array if an array of arrays
    std::unordered_map<std::string, std::unordered_map<IData, std::vector<const ArrayInfo*>>>
        elementsByOuter;
    while (true) {
        if (VL_UNCOVERABLE(!(is >> c))) return false;  // Balanced reply breaks at ')' first
        if (c == ')') break;
        if (c != '(') {
            VL_WARN_MT(__FILE__, __LINE__, "randomize",
                       "Internal: Unable to parse solver's response: invalid S-expression");
            return false;
        }
        std::string idx;
        std::vector<std::string> indices;
        const std::string term = readSMTTerm(is);
        std::string value = readSMTLastTerm(is);
        // A scalar array's element is named by its own constant
        const auto scalarIt = m_scalarElems.find(term);
        const std::string name = termVarName(term, indices);
        const auto it = m_vars.find(name);
        if (it == m_vars.end()) {
            VL_WARN_MT(__FILE__, __LINE__, "randomize",
                       "Internal: Unable to parse solver's response: unknown variable");
            return false;
        }
        const VlRandomVar& varr = *it->second;
        // Not written, though answered and checked like any other
        bool skipped = false;
        if (!varr.randModeIdxNone()) {
            // Static rand vars have their rand_mode in a class-package shared queue,
            // not the per-instance one.
            const VlQueue<CData>* const modep
                = m_staticVars.count(name) ? m_static_randmodep : m_randmodep;
            skipped = modep && !modep->at(varr.randModeIdx());
        }
        skipped = skipped || isDisabledName(name) || m_unnamedMembers.count(name)
                  || (m_sizeSolve && !m_sizeVars.count(name));
        // An array asked whole (see applyModel), or one array of an array of arrays: each
        // element registered of it, from the stores
        const size_t storesDim = indices.size();  // The dimension the stores index
        if (wholep && wholep->count(name) && static_cast<int>(storesDim) + 1 == varr.dimension()) {
            const auto firstIt = m_arr_vars.find({name, 0});
            std::unordered_map<IData, std::string> stores;
            std::string base;
            if (firstIt == m_arr_vars.end()
                || (storesDim && !smtLiteralOfWidth(indices[0], firstIt->second->m_idxWidths[0]))
                || !smtArrayStores(value, firstIt->second->m_idxWidths[storesDim], varr.width(),
                                   stores, base)) {
                *fallbackp = true;
                return false;
            }
            IData outer = 0;  // Of an array of arrays, the index of the array
            if (storesDim) {
                parseSMTNum(firstIt->second->m_idxWidths[0], WDataOutP::external(&outer),
                            indices[0]);
            }
            // The elements registered, by the index of their array of an array of arrays
            auto& byOuter = elementsByOuter[name];
            if (byOuter.empty()) {
                for (int k = 0;; ++k) {
                    const auto elemIt = m_arr_vars.find({name, k});
                    if (elemIt == m_arr_vars.end()) break;
                    const ArrayInfo& info = *elemIt->second;
                    byOuter[storesDim ? info.m_indices[0] : 0].push_back(&info);
                }
            }
            // An array not asked, of no element registered, is no model of the one asked
            const auto outerIt = byOuter.find(outer);
            if (outerIt == byOuter.end()) {
                *fallbackp = true;
                return false;
            }
            for (const ArrayInfo* const infop : outerIt->second) {
                const ArrayInfo& info = *infop;
                if (!answered.insert(info.m_name).second) {
                    VL_WARN_MT(__FILE__, __LINE__, "randomize",
                               "Internal: Unable to parse solver's response: repeated variable");
                    return false;
                }
                if (skipped) continue;
                const auto storeIt = stores.find(info.m_indices[storesDim]);
                std::ostringstream ss;
                ss << "#x" << std::hex << std::setw(8) << std::setfill('0') << info.m_index;
                staged.emplace_back(&varr, ss.str(),
                                    storeIt == stores.end() ? base : storeIt->second);
            }
            continue;
        }
        smtIndexedToBinary(value, varr.width());
        std::string element = varr.name();
        if (scalarIt != m_scalarElems.end()) {
            const ArrayInfo& info = *scalarIt->second.second;
            element = info.m_name;
            std::ostringstream ss;
            ss << "#x" << std::hex << std::setw(8) << std::setfill('0') << info.m_index;
            idx = ss.str();
        } else if (varr.dimension() || !indices.empty()) {
            // An index within the sort can still name no registered element
            const ArrayInfo* infop = nullptr;
            if (elementName(varr, indices, element)) {
                // The elements of the array by name, listed once for the reply
                const std::string base = generateKey(element, 0).first;
                auto& elems = elementsByName[base];
                if (elems.empty()) {
                    for (auto elemIt = m_arr_vars.lower_bound({base, 0});
                         elemIt != m_arr_vars.end() && elemIt->first.first == base; ++elemIt) {
                        elems.emplace(elemIt->second->m_name, elemIt->second.get());
                    }
                }
                const auto found = elems.find(element);
                if (found != elems.end()) infop = found->second;
            }
            if (!infop) {
                VL_WARN_MT(__FILE__, __LINE__, "randomize",
                           "Internal: Unable to parse solver's response: invalid array index");
                return false;
            }
            std::ostringstream ss;
            ss << "#x" << std::hex << std::setw(8) << std::setfill('0') << infop->m_index;
            idx = ss.str();
        }
        // By element, so the same element written in two notations is still a repeat
        if (!answered.insert(element).second) {
            VL_WARN_MT(__FILE__, __LINE__, "randomize",
                       "Internal: Unable to parse solver's response: repeated variable");
            return false;
        }
        // Reject before any commit, so a bad value later in the reply cannot leave earlier
        // ones written, and before skipping a variable not written, as a malformed reply is
        // not a model whatever is kept from it
        if (!validSMTNum(value) || !smtValueOfWidth(value, varr.width())) {
            VL_WARN_MT(__FILE__, __LINE__, "randomize",
                       "Internal: Unable to parse solver's response: invalid value");
            return false;
        }
        if (skipped) continue;
        staged.emplace_back(&varr, idx, value);
    }
    if (answered.size() != requested) {
        VL_WARN_MT(__FILE__, __LINE__, "randomize",
                   "Internal: Unable to parse solver's response: incomplete model");
        return false;
    }
    for (const auto& entry : staged) {
        keepRoundValues(*std::get<0>(entry));
        setSolved(*std::get<0>(entry), std::get<1>(entry), std::get<2>(entry));
    }
    return true;
}

void VlRandomizerState::hard(std::string constraint, std::initializer_list<const char*> varNames,
                             const char* filename, uint32_t linenum, const char* source,
                             uint32_t column) {
    if (VL_UNLIKELY(!m_nullReads.empty())) nullReadCheck(constraint, filename, linenum);
    m_constraints.emplace_back(std::move(constraint));
    // Stored for every constraint: a randomize() with clause registers its constraints
    // before markRandc() marks its randc variables, so whether the names are needed isn't
    // known yet here
    m_constraintVarNames.insert(m_constraintVarNames.end(), varNames.begin(), varNames.end());
    m_constraintVarEnds.push_back(m_constraintVarNames.size());
    m_constraintTablesHash.push_back(m_pendingTablesHash);
    m_pendingTablesHash = 0;
    // Format constraint location: "filename:linenum   source"
    if (filename[0] != '\0' || source[0] != '\0') {
        std::string line;
        if (filename[0] != '\0') {
            line = std::string(filename) + ":" + std::to_string(linenum);
            if (source[0] != '\0') line += "   " + std::string(source);
        } else {
            line = source;
        }
        m_constraints_line.emplace_back(std::move(line));
        m_constraintsColumn.push_back(column);
    }
}

void VlRandomizerState::soft(std::string constraint, std::initializer_list<std::string> varNames,
                             const char* filename, uint32_t linenum, const char* /*source*/,
                             uint32_t column) {
    if (VL_UNLIKELY(!m_nullReads.empty())) nullReadCheck(constraint, filename, linenum);
    m_softConstraints.emplace_back(std::move(constraint));
    softSite(m_softIdNext, filename, linenum, column, false);
    m_softIds.push_back(m_softIdNext++);
    m_softVarNames.insert(m_softVarNames.end(), varNames.begin(), varNames.end());
    m_softVarEnds.push_back(m_softVarNames.size());
    m_pendingTablesHash = 0;
}

void VlRandomizerState::softSite(uint32_t id, const char* filename, uint32_t linenum,
                                 uint32_t column, bool pick) {
    if (m_softSites.size() <= id) m_softSites.resize(id + 1);
    m_softSites[id] = {filename, linenum, column, pick};
}

const VlRandomizerState::SoftSite& VlRandomizerState::softSite(uint32_t id) const {
    // Every number of a soft constraint or dist pick is registered with its site
    if (VL_UNCOVERABLE(id >= m_softSites.size())) {
        VL_FATAL_MT(__FILE__, __LINE__, "randomize",  // LCOV_EXCL_LINE
                    "Internal: a soft constraint without its site");
    }
    return m_softSites[id];
}

bool VlRandomizerState::hold_softs(bool flag) {
    if (!flag) {
        m_softHold.held.clear();
    } else if (!m_softHold.on) {
        // The soft constraints, not the dist picks, the last solve kept
        m_softHold.held.assign(m_softKept.size(), false);
        for (const uint32_t id : m_softIds) {
            if (id < m_softKept.size() && m_softKept[id]) m_softHold.held[id] = true;
        }
        m_softHold.count = m_softIdNext;
    }
    m_softHold.on = flag;
    return true;
}

void VlRandomizerState::soft_dist(std::string constraint,
                                  std::initializer_list<std::string> varNames,
                                  const char* filename, uint32_t linenum, const char* /*source*/,
                                  uint32_t column) {
    if (VL_UNLIKELY(!m_nullReads.empty())) nullReadCheck(constraint, filename, linenum);
    m_distPicks.emplace_back(std::move(constraint));
    softSite(m_softIdNext, filename, linenum, column, true);
    m_distPickIds.push_back(m_softIdNext++);
    m_distPickVarNames.insert(m_distPickVarNames.end(), varNames.begin(), varNames.end());
    m_distPickVarEnds.push_back(m_distPickVarNames.size());
    m_pendingTablesHash = 0;
}

// Remove the soft constraints of 'constraints' for which drop(id, namesBegin, namesEnd) holds,
// given its number in ids and its names, flattened in varNames and ended by varEnds, in one pass
// keeping the order of the others
using NameIt = std::vector<std::string>::const_iterator;
template <typename T_Drop>
static void removeSoftsIf(std::vector<std::string>& constraints, std::vector<uint32_t>& ids,
                          std::vector<std::string>& varNames, std::vector<size_t>& varEnds,
                          T_Drop drop) {
    size_t kept = 0;
    size_t keptNames = 0;
    size_t begin = 0;
    for (size_t i = 0; i < constraints.size(); ++i) {
        const size_t end = varEnds[i];
        if (!drop(ids[i], varNames.cbegin() + begin, varNames.cbegin() + end)) {
            if (kept != i) {
                constraints[kept] = std::move(constraints[i]);
                ids[kept] = ids[i];
            }
            // Names move only once an earlier constraint was removed, never onto themselves
            if (keptNames != begin) {
                std::move(varNames.begin() + begin, varNames.begin() + end,
                          varNames.begin() + keptNames);
            }
            keptNames += end - begin;
            varEnds[kept++] = keptNames;
        }
        begin = end;
    }
    constraints.resize(kept);
    ids.resize(kept);
    varNames.resize(keptNames);
    varEnds.resize(kept);
}

void VlRandomizerState::disable_soft(const std::string& varName) {
    m_fastDisabled = true;  // Retain the existing conditional disable-soft protocol
    // IEEE 1800-2023 18.5.13.2: Remove the soft constraints the variable directly appears in
    const auto named = [&](uint32_t, NameIt begin, NameIt end) {
        return std::find(begin, end, varName) != end;
    };
    removeSoftsIf(m_softConstraints, m_softIds, m_softVarNames, m_softVarEnds, named);
    removeSoftsIf(m_distPicks, m_distPickIds, m_distPickVarNames, m_distPickVarEnds, named);
}

void VlRandomizerState::disable_soft_guarded(const std::string& varName, const std::string& keep) {
    m_fastDisabled = true;  // Solved twice, see nextGuarded
    // Whether the soft constraints are kept is read from a hidden variable, numbered in the
    // order of the texts, as a directive in a loop is set up for each element. One text, as of
    // the names of one directive, has one.
    const auto pair = m_guardedVars.emplace(keep, "");
    if (pair.second) {
        const size_t k = m_guardedVars.size() - 1;
        pair.first->second = "__Vguard" + std::to_string(k);
        if (m_guardedBits.size() <= k) m_guardedBits.resize(k + 1, 0);
        write_var(m_guardedBits[k], 1, pair.first->second, 0);
        hard("(__Vbv (= " + pair.first->second + " " + keep + "))");
    }
    const std::string& guardVar = pair.first->second;
    // The soft constraints registered so far that the variable directly appears in
    GuardedDisable disable{guardVar, {}};
    const auto collect
        = [&](const std::vector<uint32_t>& ids, const std::vector<std::string>& varNames,
              const std::vector<size_t>& varEnds) {
              size_t begin = 0;
              for (size_t i = 0; i < ids.size(); ++i) {
                  const size_t end = varEnds[i];
                  if (std::find(varNames.begin() + begin, varNames.begin() + end, varName)
                      != varNames.begin() + end) {
                      disable.softIds.push_back(ids[i]);
                  }
                  begin = end;
              }
          };
    collect(m_softIds, m_softVarNames, m_softVarEnds);
    collect(m_distPickIds, m_distPickVarNames, m_distPickVarEnds);
    m_guardedDisables.push_back(std::move(disable));
}

bool VlRandomizerState::nextGuarded(VlRNGReseeds& rngr) {
    // IEEE 1800-2023 18.5.13.2 for a directive under a guard reading random variables: the
    // guard is decided as without the directive, which then applies in that solution. So the
    // first solve keeps every soft constraint; if a guard holds in its solution, the second
    // pins every guard as it was there, and drops the soft constraints of the directives whose
    // guard holds. It continues the randc history and the sizes the first started from.
    const auto randcUsed = m_randcUsedValues;
    const bool sizeSolved = m_sizeSolved;
    const std::map<std::string, std::string> layerValues = m_sizeLayerValues;
    KeptValues before;  // The values before the call, set again if it fails after the first
    keepVars(before);
    if (!nextSolve(rngr, false, false)) return false;
    m_sizeLayerValues = layerValues;
    std::unordered_set<uint32_t> dropped;
    m_guardedPins.clear();
    for (const GuardedDisable& disable : m_guardedDisables) {
        const bool kept = *static_cast<const CData*>(m_vars.at(disable.guardVar)->datap(0)) & 1;
        m_guardedPins.push_back("(__Vbv (= " + disable.guardVar + (kept ? " #b1))" : " #b0))"));
        if (!kept) dropped.insert(disable.softIds.begin(), disable.softIds.end());
    }
    if (dropped.empty()) {
        m_guardedPins.clear();
        return true;
    }
    // The soft constraints are set up again for the next call, but kept for a later solve of
    // this one, as of its function-call rounds
    const auto softs
        = std::make_tuple(m_softConstraints, m_softIds, m_softVarNames, m_softVarEnds, m_distPicks,
                          m_distPickIds, m_distPickVarNames, m_distPickVarEnds);
    const auto isDropped = [&](uint32_t id, NameIt, NameIt) { return dropped.count(id) != 0; };
    removeSoftsIf(m_softConstraints, m_softIds, m_softVarNames, m_softVarEnds, isDropped);
    removeSoftsIf(m_distPicks, m_distPickIds, m_distPickVarNames, m_distPickVarEnds, isDropped);
    m_randcUsedValues = randcUsed;
    m_sizeSolved = sizeSolved;
    // Satisfiable, as the first solve was with more soft constraints kept; if the solver still
    // fails, the first solution stands, but if it could not decide a soft constraint, which
    // fails the call, the values before the call are set again
    const bool solved = nextSolve(rngr, false, false);
    const bool undecided = !solved && m_softUndecided;
    if (!solved) m_unsat = false;
    if (undecided) setValues(before);  // The randc cycles too, see nextRandomize
    m_guardedPins.clear();
    std::tie(m_softConstraints, m_softIds, m_softVarNames, m_softVarEnds, m_distPicks,
             m_distPickIds, m_distPickVarNames, m_distPickVarEnds)
        = softs;
    return !undecided;
}

void VlRandomizerState::set_nested_busy(bool flag) {
    m_nestedBusy = flag;
    m_nestedNames.clear();
    m_nestedArrayNames.clear();
    if (flag) {
        for (const auto& pair : m_vars) {
            if (!pair.second->isArray()) {
                m_nestedNames.emplace(pair.second->datap(0), pair.first);
            } else {
                NestedArrayKey key;
                if (nestedArrayKey(pair.first, *pair.second, key)) {
                    m_nestedArrayNames.emplace(key, pair.first);
                }
            }
        }
    }
}

bool VlRandomizerState::nestedArrayKey(const std::string& name, const VlRandomVar& var,
                                       NestedArrayKey& keyr) const {
    const auto it = m_arr_vars.find(generateKey(name, 0));
    if (it == m_arr_vars.end()) return false;
    keyr = NestedArrayKey{it->second->m_datap, var.width(), var.dimension()};
    return true;
}

void VlRandomizerState::merge_nested(const VlRandomizerState& from, const std::string& path) {
    // Into the randomizer all objects of the solve merge into, see nested_into
    if (m_nestedIntop) {
        m_nestedIntop->merge_nested(from, from.m_nestedPath);
        return;
    }
    // A reason the merged object's randomize() fails, as a read through a null handle, fails
    // the call it is merged into (IEEE 1800-2023 18.5.12), also of an object merged on the way,
    // as each merges here
    if (from.failed()) {
        fail_pending(from.m_failPending, from.m_failFilename, from.m_failLinenum,
                     from.m_failWarned);
    }
    m_fastDisabled = true;  // The merged constraints are solved, not sampled
    // Its variables that may follow others (see definedVars), by their storage, as here
    m_defined.insert(m_defined.end(), from.m_defined.begin(), from.m_defined.end());
    m_opaque.insert(m_opaque.end(), from.m_opaque.begin(), from.m_opaque.end());
    m_definedValid = false;
    auto& nested = m_nested[path];
    // The constraints of 'from' are kept as they are, in an SMT let binding the names of its
    // variables to their names here: those registered here for the same storage, else the
    // names prefixed by the path. All its variables are bound, as the names each constraint
    // records (for randc) are not complete, e.g. not those formatted at runtime. They are its
    // own and those of the objects it reads, as the objects it holds merge here, not into it
    // (see nested_into), so each object's constraints are bound once.
    std::string bindings;
    std::unordered_map<std::string, std::string> bound;  // Each name the binding binds, to its
    std::unordered_map<std::string, std::string> renames;  // Its variable names to names here
    // The storage of its scalars it solves, as one frozen through a handle of rand_mode off can
    // alias one random through another (IEEE 1800-2023 18.8)
    std::unordered_set<const void*> randomStorage;
    for (const auto& pair : from.m_vars) {
        if (!pair.second->isArray() && !from.isFrozenVar(pair.first, *pair.second)) {
            randomStorage.insert(pair.second->datap(0));
        }
    }
    for (const auto& pair : from.m_vars) {
        const VlRandomVar& var = *pair.second;
        const size_t before = nested.first.size();
        const std::string name = mergeVar(from, pair.first, path, nested.first);
        const bool isNew = nested.first.size() != before;
        const auto domainIt = from.m_enumDomains.find(pair.first);
        if (domainIt != from.m_enumDomains.end()) m_enumDomains.emplace(name, domainIt->second);
        const auto rangesIt = from.m_enumRanges.find(pair.first);
        if (rangesIt != from.m_enumRanges.end()) m_enumRanges.emplace(name, rangesIt->second);
        if (!from.isFrozenVar(pair.first, var)) {
            // Random, though frozen as registered by an object merged before
            if (!isNew && m_nestedFrozen.erase(name)) m_disabledVars.erase(name);
        } else if (isNew && (var.isArray() || !randomStorage.count(var.datap(0)))
                   && m_disabledVars.insert(name).second) {
            // Frozen only where no other registration of its storage is random
            nested.second.push_back(name);
            m_nestedFrozen.insert(name);
        }
        if (from.m_randcVarNames.count(pair.first)) m_randcVarNames.insert(name);
        renames.emplace(pair.first, name);
        if (var.scalar()) {
            // Its constraints name its elements as under the path (see elemTerm): bound only
            // where the array is named otherwise here, as of storage merged before
            if (name != path + '.' + pair.first)
                mergeScalarBindings(from, pair.first, path, name, bindings, bound);
            continue;
        }
        bindings += " (" + pair.first + " " + name + ")";
        bound.emplace(pair.first, name);
    }
    // Its fresh constants (see fresh_const()) are constants of their own here
    for (const std::string& fresh : from.m_freshVars) {
        const std::string name = "__Vf" + std::to_string(m_freshVars.size());
        m_freshVars.push_back(name);
        bindings += " (" + fresh + " " + name + ")";
    }
    // Its reads through non-rand class handles are reads here, resolved when the whole solve
    // is known (see emitDeclares), never binding or disabling a variable
    for (const Candidate& cand : from.m_candidates) {
        std::string name = "__Vq" + std::to_string(m_candidates.size());
        bindings += " (" + cand.name + " " + name + ")";
        m_candidates.push_back(cand);
        m_candidates.back().name = std::move(name);
        m_candidates.back().constraint = m_constraints.size() + cand.constraint;
    }
    const std::string letBegin = bindings.empty() ? "" : "(let (" + bindings + ") ";
    const std::string letEnd = bindings.empty() ? "" : ")";
    // Its tables, under their names, read through the same binding
    for (size_t j = 0; j < from.m_tables.size(); ++j) {
        m_tables.push_back(letBegin + from.m_tables[j] + letEnd);
        m_tableHeads.push_back(from.m_tableHeads[j]);
        m_tableNames.push_back(from.m_tableNames[j]);
        m_tableNeeds.push_back(from.m_tableNeeds[j]);
    }
    for (size_t i = 0; i < from.m_constraints.size(); ++i) {
        m_constraints.push_back(letBegin + from.m_constraints[i] + letEnd);
        m_constraintVarEnds.push_back(m_constraintVarNames.size());
        m_constraintTablesHash.push_back(from.m_constraintTablesHash[i]);
        if (i < from.m_constraints_line.size()) {
            m_constraints_line.push_back(from.m_constraints_line[i]);
            m_constraintsColumn.push_back(from.m_constraintsColumn[i]);
        }
    }
    // The bounds its constraints put on its variables, of the same storage here
    for (const auto& pair : from.m_upperBits) upperBound(pair.first, pair.second);
    // Its soft constraints after those here, and the picks of its dists after the picks here
    std::unordered_map<uint32_t, uint32_t> mergedIds;  // Numbers of its soft constraints here
    const auto mergeSofts =
        [&](const std::vector<std::string>& fromConstraints, const std::vector<uint32_t>& fromIds,
            const std::vector<std::string>& fromNames, const std::vector<size_t>& fromEnds,
            std::vector<std::string>& constraints, std::vector<uint32_t>& ids,
            std::vector<std::string>& names, std::vector<size_t>& ends) {
            size_t begin = 0;
            for (size_t i = 0; i < fromConstraints.size(); ++i) {
                constraints.push_back(letBegin + fromConstraints[i] + letEnd);
                mergedIds.emplace(fromIds[i], m_softIdNext);
                const SoftSite& site = from.softSite(fromIds[i]);
                softSite(m_softIdNext, site.filename, site.linenum, site.column, site.pick);
                ids.push_back(m_softIdNext++);
                for (size_t n = begin; n < fromEnds[i]; ++n) {
                    names.push_back(renamedVar(renames, fromNames[n]));
                }
                ends.push_back(names.size());
                begin = fromEnds[i];
            }
        };
    mergeSofts(from.m_softConstraints, from.m_softIds, from.m_softVarNames, from.m_softVarEnds,
               m_softConstraints, m_softIds, m_softVarNames, m_softVarEnds);
    mergeSofts(from.m_distPicks, from.m_distPickIds, from.m_distPickVarNames,
               from.m_distPickVarEnds, m_distPicks, m_distPickIds, m_distPickVarNames,
               m_distPickVarEnds);
    // Its dists, of its terms through the same binding, its soft ones of its soft constraints
    // here, or of a number no soft constraint has if it disabled theirs
    for (const DistSite& site : from.m_dists) {
        m_dists.push_back(site);
        DistSite& merged = m_dists.back();
        merged.target = letBegin + site.target + letEnd;
        merged.varNamesFound = false;
        // Of a variable alone, its value drawn kept under its name here (see drawRowGuards)
        if (!bindings.empty() && site.target.find_first_of(" ()") == std::string::npos) {
            const auto it = bound.find(site.target);
            merged.valueName = it != bound.end() ? it->second : site.target;
        }
        if (site.soft) {
            const auto it = mergedIds.find(site.softId);
            if (it != mergedIds.end()) {
                merged.softId = it->second;
            } else {
                softSite(m_softIdNext, site.filename, site.linenum, site.column, false);
                merged.softId = m_softIdNext++;
            }
        }
    }
    // Its directives under guards, on its soft constraints here, the guards under their names
    // here
    for (const GuardedDisable& disable : from.m_guardedDisables) {
        GuardedDisable merged{renamedVar(renames, disable.guardVar), {}};
        for (const uint32_t id : disable.softIds) merged.softIds.push_back(mergedIds.at(id));
        m_guardedDisables.push_back(std::move(merged));
    }
    mergeRowChains(from, renames);
    for (const auto& pin : from.m_frozenPins) {
        m_frozenPins.emplace_back(renamedVar(renames, pin.first), letBegin + pin.second + letEnd);
    }
    for (const auto& entry : from.m_freeBits) {
        for (const auto& range : entry.second) {
            freeBits(renamedVar(renames, entry.first), range.first, range.second);
        }
    }
    // Arrays whose elements are to be distinct, under keys of their own here, above those the
    // holder's own constraints use
    uint32_t key = std::max(m_uniqueArrays.empty() ? 0 : m_uniqueArrays.rbegin()->first + 1,
                            uint32_t{s_mergedUniqueKey});
    for (const auto& keyNames : from.m_uniqueArrays) {
        std::unordered_set<std::string>& names = m_uniqueArrays[key++];
        for (const std::string& name : keyNames.second) names.insert(renamedVar(renames, name));
    }
    for (const auto& pair : from.m_solveBefore) {
        m_solveBefore.emplace_back(
            SolveBeforeRef{renamedVar(renames, pair.first.name), pair.first.lsb, pair.first.width},
            SolveBeforeRef{renamedVar(renames, pair.second.name), pair.second.lsb,
                           pair.second.width});
    }
}

std::string VlRandomizerState::mergeVar(const VlRandomizerState& from, const std::string& fromName,
                                        const std::string& path,
                                        std::vector<std::string>& addedr) {
    const VlRandomVar& var = *from.m_vars.at(fromName);
    const std::string name = path + "." + fromName;
    if (var.isArray()) {
        // Named by its elements, so registered here by name, unless one registered here has
        // the same storage, as of an object whose constraints two objects merged hold
        NestedArrayKey key;
        if (from.nestedArrayKey(fromName, var, key)) {
            const auto it = m_nestedArrayNames.find(key);
            if (it != m_nestedArrayNames.end()) return it->second;
            m_nestedArrayNames.emplace(key, name);
        }
        if (m_vars.emplace(name, var.renamed(name)).second) {
            mergeArrayElements(from, fromName, name);
            addedr.push_back(name);
        }
        return name;
    }
    // One registered here for the same storage keeps its name
    const auto pair = m_nestedNames.emplace(var.datap(0), name);
    if (pair.second) {
        m_vars[name] = var.renamed(name);
        addedr.push_back(name);
    }
    return pair.first->second;
}

void VlRandomizerState::mergeScalarBindings(const VlRandomizerState& from,
                                            const std::string& fromName, const std::string& path,
                                            const std::string& name, std::string& bindingsr,
                                            std::unordered_map<std::string, std::string>& boundr) {
    const VlRandomVar& var = *m_vars.at(name);
    for (int idx = 0;; ++idx) {
        const auto it = from.m_arr_vars.find(generateKey(fromName, idx));
        if (it == from.m_arr_vars.end()) break;
        const std::vector<IData>& indices = it->second->m_indices;
        std::string fromElem;
        if (indices.size() == 1) {
            VlRandomVar::elementNameOf(fromElem, path + '.' + fromName, indices[0], "__Vs");
        } else {
            VlRandomVar::elementNameOf(fromElem, path + '.' + fromName, indices, "__Vs");
        }
        const std::string elem = var.elementName(indices);
        bindingsr += " (" + fromElem + " " + elem + ")";
        boundr.emplace(std::move(fromElem), elem);
    }
}

void VlRandomizerState::mergeRowChains(
    const VlRandomizerState& from, const std::unordered_map<std::string, std::string>& renames) {
    // A chain's description holds only of the constraints of its own randomizer, which here
    // other constraints may couple to its variables (see SpreadCoupling). The value a dist
    // draws for a selector holds of all of them (see solveDist), and the ties of the rows of
    // the branch it takes are assumptions, each dropped if it conflicts, so the chains of
    // drawn selectors stand here. Of others, the shares of their branches would not.
    std::vector<int> guardsHere(from.m_rowGuards.size(), -1);
    for (size_t begin = 0; begin < from.m_rowGuards.size();) {
        size_t end = begin + 1;
        while (end < from.m_rowGuards.size() && !from.m_rowGuards[end].chainStart) ++end;
        if (from.m_rowGuards[begin].drawn) {
            for (size_t i = begin; i < end; ++i) {
                guardsHere[i] = static_cast<int>(m_rowGuards.size());
                m_rowGuards.push_back(from.m_rowGuards[i]);
                m_rowGuardNames.push_back(renamedVar(renames, from.m_rowGuardNames[i]));
            }
        }
        begin = end;
    }
    for (const FastConstraint& target : from.m_rowTargets) {
        if (target.guard < 0 || guardsHere[target.guard] < 0) continue;
        m_rowTargets.push_back(target);
        m_rowTargets.back().guard = guardsHere[target.guard];
    }
}

void VlRandomizerState::mergeArrayElements(const VlRandomizerState& from,
                                           const std::string& fromName, const std::string& name) {
    for (int idx = 0;; ++idx) {
        const auto it = from.m_arr_vars.find(generateKey(fromName, idx));
        if (it == from.m_arr_vars.end()) break;
        const ArrayInfo& info = *it->second;
        // The element's name is the array's, possibly with its indices
        m_arr_vars[generateKey(name, idx)] = std::make_shared<const ArrayInfo>(
            name + info.m_name.substr(fromName.size()), info.m_datap, info.m_index, info.m_indices,
            info.m_idxWidths);
    }
}

std::string
VlRandomizerState::renamedVar(const std::unordered_map<std::string, std::string>& renames,
                              const std::string& name) {
    const auto it = renames.find(name);
    return it == renames.end() ? name : it->second;
}

void VlRandomizerState::clear_nested(const std::string& path) {
    m_nestedCleared.push_back(path);
    // What was merged for it is in the randomizer all objects of the solve merge into (see
    // nested_into), there under its path, or under keys that randomizer clears with the path of
    // the first object on the way whose merges are keyed; the reads through the path are here
    if (m_nestedIntop) {
        if (m_nestedKeyTop.empty()) m_nestedIntop->clear_nested(m_nestedPath + '.' + path);
        clearNestedReads(path);
        return;
    }
    const auto chainIt = m_nestedChains.find(path);
    if (chainIt != m_nestedChains.end()) {
        const std::vector<std::string> keys = std::move(chainIt->second);
        m_nestedChains.erase(chainIt);
        for (const std::string& key : keys) clear_nested(key);
    }
    const auto it = m_nested.find(path);
    if (it == m_nested.end()) return;
    for (const std::string& name : it->second.first) {
        const auto varIt = m_vars.find(name);
        if (varIt != m_vars.end()) eraseNestedName(varIt->first, *varIt->second);
        clear_arr_table(name);
        m_vars.erase(name);
        m_randcVarNames.erase(name);
        m_enumDomains.erase(name);
        m_enumRanges.erase(name);
    }
    for (const std::string& name : it->second.second) {
        if (m_nestedFrozen.erase(name)) m_disabledVars.erase(name);
    }
    // Before the erase, as 'path' may be the key erased (see clearConstraints)
    const std::string pathCopy = path;
    m_nested.erase(it);
    clearNestedReads(pathCopy);
}

void VlRandomizerState::eraseNestedName(const std::string& name, const VlRandomVar& var) {
    NestedArrayKey key;
    if (!var.isArray()) {
        m_nestedNames.erase(var.datap(0));
    } else if (nestedArrayKey(name, var, key)) {
        m_nestedArrayNames.erase(key);
    }
}

void VlRandomizerState::clearNestedReads(const std::string& path) {
    // The holder's own reads through the path, as its handles may hold other objects now: the
    // holder registers them again with its constraints, after the merges, whose names they
    // would otherwise give (see set_nested_busy)
    const std::string prefix = path + ".";
    auto varIt = m_vars.lower_bound(prefix);
    while (varIt != m_vars.end() && varIt->first.compare(0, prefix.size(), prefix) == 0) {
        eraseNestedName(varIt->first, *varIt->second);
        clear_arr_table(varIt->first);
        varIt = m_vars.erase(varIt);
    }
}

void VlRandomizerState::nullReadCheck(const std::string& constraint, const char* filename,
                                      uint32_t linenum) {
    if (failed()) return;
    for (const auto& nameRead : m_nullReads) {
        // The solver name as a whole term, not a prefix of a longer one
        for (size_t pos = constraint.find(nameRead.first); pos != std::string::npos;
             pos = constraint.find(nameRead.first, pos + 1)) {
            const size_t end = pos + nameRead.first.size();
            if (end != constraint.size() && constraint[end] != ' ' && constraint[end] != ')') {
                continue;
            }
            // A read not named, as through an index or a call, is reported without a name
            const std::string read = nameRead.second.empty()
                                         ? "a member of a null handle"
                                         : "'" + nameRead.second + "', a member of a null handle";
            fail_pending("randomize() constraint reads " + read
                             + ", so randomize() returns 0 (IEEE 1800-2023 18.5.12); warned once",
                         filename, linenum);
            return;
        }
    }
}

std::string VlRandomizerState::null_read(const std::string& name, const std::string& smtName) {
    m_nullReads.emplace_back(smtName, name);
    return smtName;
}

std::string VlRandomizerState::fresh_const() {
    m_freshVars.emplace_back("__Vf" + std::to_string(m_freshVars.size()));
    return m_freshVars.back();
}

std::string VlRandomizerState::termVarName(const std::string& term,
                                           std::vector<std::string>& indices) const {
    const auto it = m_scalarElems.find(term);
    return it != m_scalarElems.end() ? it->second.first->name() : parseSelect(term, indices);
}

const std::string& VlRandomizerState::elemTerm(const std::string& name, IData index) {
    const auto varIt = m_vars.find(name);
    // Of an array not registered, as of an object through a null handle (IEEE 1800-2023
    // 18.5.12), the select the solver rejects, as of an array declared whole
    if (varIt == m_vars.end()) return unregisteredTerm(name, {index});
    const VlRandomVar& var = *varIt->second;
    var.scalar(true);
    // A one-dimensional array's element at an index is the one of that ordinal
    const bool registered = m_arr_vars.find({name, static_cast<int>(index)}) != m_arr_vars.end();
    if (m_nestedIntop) {
        // Merged, named as the array is in the solve it merges into (see merge_nested)
        const std::string merged = m_nestedPath + '.' + name;
        std::string term;
        VlRandomVar::elementNameOf(term, merged, index, registered ? "__Vs" : "__Vg");
        if (registered) return *m_elemTerms.emplace(std::move(term)).first;
        return m_nestedIntop->m_ghostElems.emplace(term, GhostElem{var.width(), merged, index})
            .first->first;
    }
    if (registered) return var.elementName(index);
    std::string ghost;
    VlRandomVar::elementNameOf(ghost, name, index, "__Vg");
    return m_ghostElems.emplace(ghost, GhostElem{var.width(), name, index}).first->first;
}

const std::string& VlRandomizerState::elemTermAt(const std::string& name,
                                                 const std::vector<IData>& indices) {
    const auto varIt = m_vars.find(name);
    if (varIt == m_vars.end()) return unregisteredTerm(name, indices);
    const VlRandomVar& var = *varIt->second;
    var.scalar(true);
    // Elements are registered in row-major order, of a fixed-size array or of rows of the
    // sizes they have, so in the order of their indices: the element is found by bisection
    const auto endIt = m_arr_vars.lower_bound({name, std::numeric_limits<int>::max()});
    int lo = 0;
    int hi = endIt != m_arr_vars.begin() && std::prev(endIt)->first.first == name
                 ? std::prev(endIt)->first.second + 1
                 : 0;
    while (lo < hi) {
        const int mid = lo + (hi - lo) / 2;
        const auto midIt = m_arr_vars.find({name, mid});
        // Registered without gaps, ordinals 0 to the last
        if (VL_UNCOVERABLE(midIt == m_arr_vars.end())) {
            // LCOV_EXCL_START
            VL_FATAL_MT(__FILE__, __LINE__, "randomize", "Internal: gap in m_arr_vars");
            break;
            // LCOV_EXCL_STOP
        }
        if (midIt->second->m_indices < indices) {
            lo = mid + 1;
        } else {
            hi = mid;
        }
    }
    const auto it = m_arr_vars.find({name, lo});
    if (it != m_arr_vars.end() && it->second->m_indices == indices) {
        std::string term;
        if (m_nestedIntop) {
            // Merged, named as in the solve it merges into (see merge_nested)
            VlRandomVar::elementNameOf(term, m_nestedPath + '.' + name, indices, "__Vs");
        } else {
            term = var.elementName(indices);
        }
        return *m_elemTerms.emplace(std::move(term)).first;
    }
    // Of no index a chain reads (see elemChain): no solver index selects such an array
    const std::string array = m_nestedIntop ? m_nestedPath + '.' + name : name;
    std::string ghost;
    VlRandomVar::elementNameOf(ghost, array, indices, "__Vg");
    std::map<std::string, GhostElem>& ghosts
        = m_nestedIntop ? m_nestedIntop->m_ghostElems : m_ghostElems;
    return ghosts.emplace(ghost, GhostElem{var.width(), array, 0}).first->first;
}

const std::string& VlRandomizerState::unregisteredTerm(const std::string& name,
                                                       const std::vector<IData>& indices) {
    std::string term = name;
    for (const IData index : indices) {
        std::ostringstream os;
        os << "(select " << term << " #x" << std::hex << std::setw(8) << std::setfill('0') << index
           << ')';
        term = os.str();
    }
    return *m_elemTerms.emplace(std::move(term)).first;
}

const std::string& VlRandomizerState::elemChain(const std::string& name,
                                                const std::string& index) {
    const auto varIt = m_vars.find(name);
    if (VL_UNCOVERABLE(varIt == m_vars.end())) {
        VL_FATAL_MT(__FILE__, __LINE__, "randomize", "elemChain of an unregistered array");
    }
    varIt->second->scalar(true);
    // The same index term selects the same element
    const auto it
        = std::find_if(m_chainElems.begin(), m_chainElems.end(), [&](const ChainElem& elem) {
              return elem.m_array == name && elem.m_index == index;
          });
    if (it != m_chainElems.end()) return it->m_name;
    std::string chain;
    VlRandomVar::elementNameOf(chain, name, static_cast<IData>(m_chainElems.size()), "__Vc");
    m_chainElems.push_back(ChainElem{chain, name, index});
    return m_chainElems.back().m_name;
}

// Each chain element's constant (see elemChain): the element at its index if declared, else
// the earlier chain element of the array at the same index, else a constant of its own,
// '<name>__Vu<n>', declared but not read back. Linear in the array's declared elements.
void VlRandomizerState::emitChainDefines(std::ostream& os) const {
    for (size_t i = 0; i < m_chainElems.size(); ++i) {
        const ChainElem& chain = m_chainElems[i];
        const VlRandomVar& var = *m_vars.at(chain.m_array);
        std::string own;
        VlRandomVar::elementNameOf(own, chain.m_array, static_cast<IData>(i), "__Vu");
        os << "(declare-fun " << own << " () (_ BitVec " << var.width() << "))\n";
        std::string term = own;
        const auto addCase = [&](const std::string& indexTerm, const std::string& valueTerm) {
            term = "(ite (= " + chain.m_index + " " + indexTerm + ") " + valueTerm + " " + term
                   + ")";
        };
        const auto hexIndex = [](IData index) {
            std::ostringstream ss;
            ss << "#x" << std::hex << std::setw(8) << std::setfill('0') << index;
            return ss.str();
        };
        for (size_t j = 0; j < i; ++j) {
            const ChainElem& earlier = m_chainElems[j];
            if (earlier.m_array == chain.m_array) addCase(earlier.m_index, earlier.m_name);
        }
        for (const auto& ghost : m_ghostElems) {
            if (ghost.second.m_array == chain.m_array) {
                addCase(hexIndex(ghost.second.m_index), ghost.first);
            }
        }
        for (auto it = m_arr_vars.lower_bound({chain.m_array, 0});
             it != m_arr_vars.end() && it->first.first == chain.m_array; ++it) {
            const IData index = it->second->m_indices[0];
            addCase(hexIndex(index), var.elementName(index));
        }
        os << "(define-fun " << chain.m_name << " () (_ BitVec " << var.width() << ") " << term
           << ")\n";
    }
}

std::string VlRandomizerState::addCandidate(const void* datap, int width,
                                            const std::string& value) {
    // Solved, the constraints read the variable the solve has for it, if any
    m_fastDisabled = true;
    std::string name = "__Vq" + std::to_string(m_candidates.size());
    m_candidates.push_back(Candidate{name, datap, width, value, m_constraints.size()});
    return name;
}

bool VlRandomizerState::inRandomSet(const void* objp, bool own) const {
    // Only in a randomize() that recorded its object, so not randomize(null), whose reads stay
    // state
    const VlRandomizerState* rootp = this;
    while (rootp->m_nestedIntop) rootp = rootp->m_nestedIntop;
    if (rootp->m_randomObjps.empty() || (own && m_ownObjps.empty() && !m_nestedIntop)) {
        return false;
    }
    for (const VlRandomizerState* statep = this; statep; statep = statep->m_nestedIntop) {
        if ((own ? statep->m_ownObjps : statep->m_randomObjps).count(objp)) return true;
    }
    return false;
}

void VlRandomizerState::resolveObjectReads() {
    // Each read is resolved once. nextRandomize() runs again for the phases of a call, and the
    // variables of the reads are kept until clearConstraints(). Only reads by their object are
    // resolved.
    const size_t from = m_resolvedCandidates;
    m_resolvedCandidates = m_candidates.size();
    if (std::none_of(m_candidates.begin() + from, m_candidates.end(),
                     [](const Candidate& cand) { return cand.objp; })) {
        return;
    }
    std::unordered_set<const void*> registered;
    for (const auto& var : m_vars) {
        if (!var.second->dimension()) registered.insert(var.second->datap(0));
    }
    for (size_t i = from; i < m_candidates.size(); ++i) {
        const Candidate& cand = m_candidates[i];
        if (!cand.objp || registered.count(cand.datap) || !cand.active
            || !inRandomSet(cand.objp)) {
            continue;
        }
        if (cand.randc) {
            // A variable of its own would not cycle with the member (IEEE 1800-2023 18.4.2)
            state_constr(cand.readName, cand.filename, cand.linenum,
                         "a randc member no constraint of its object names");
            continue;
        }
        const std::string name = "__Vmo" + std::to_string(m_objectReadVars.size());
        m_vars[name]
            = std::make_shared<const VlRandomVar>(name, cand.width, const_cast<void*>(cand.datap),
                                                  0, std::numeric_limits<std::uint32_t>::max());
        if (cand.domain) enum_domain(name, cand.domain);
        m_objectReadVars.push_back(name);
        registered.insert(cand.datap);
    }
}

void VlRandomizerState::clearConstraints() {
    m_stringKeys.newGeneration();
    m_candidates.clear();
    // Registered again for the reads the setup makes again (see resolveObjectReads)
    for (const std::string& name : m_objectReadVars) {
        m_vars.erase(name);
        m_enumDomains.erase(name);
    }
    m_objectReadVars.clear();
    m_resolvedCandidates = 0;
    m_randomObjps.clear();
    m_ownObjps.clear();
    m_nestedIntop = nullptr;
    m_nestedPath.clear();
    m_dists.clear();
    for (auto& hidden : m_nativeHidden) m_vars.emplace(std::move(hidden));
    m_nativeHidden.clear();
    m_nativeArrays.clear();
    m_nativeOrder.clear();
    m_nativeLastp = nullptr;
    m_ghostElems.clear();
    m_elemTerms.clear();
    m_chainElems.clear();
    m_nullReads.clear();
    m_failPending.clear();
    m_failFilename = nullptr;
    m_nestedKeyTop.clear();
    m_nestedSeen.clear();
    m_nestedChains.clear();
    m_fastConstraints.clear();
    m_spreadConstraints.clear();
    m_spreadAliases.clear();
    m_defined.clear();
    m_opaque.clear();
    m_definedValid = false;
    m_spreadGuards.clear();
    m_rowGuards.clear();
    m_rowGuardNames.clear();
    m_rowTargets.clear();
    m_spreadSums.clear();
    m_fastDisabled = false;
    m_constraints.clear();
    m_freshVars.clear();
    m_upperBits.clear();
    m_constraintVarNames.clear();
    m_constraintVarEnds.clear();
    m_constraints_line.clear();
    m_constraintsColumn.clear();
    m_solveBefore.clear();
    m_softConstraints.clear();
    m_softIds.clear();
    m_softVarNames.clear();
    m_softVarEnds.clear();
    m_distPicks.clear();
    m_distPickIds.clear();
    m_softIdNext = 0;
    m_softSites.clear();
    m_distPickVarNames.clear();
    m_distPickVarEnds.clear();
    // What merge_nested() added, also under the names it found for the same storage, as the
    // handles may hold other objects for the merges that follow (see clear_nested()); and the
    // reads through the paths cleared, also where nothing was merged, as an object merged
    // under another path first (see nested_seen), so no name of one is found for the storage
    // of an object the handle holds now
    std::vector<std::string> clearedPaths = std::move(m_nestedCleared);
    while (!m_nested.empty()) clear_nested(m_nested.begin()->first);
    for (const std::string& path : clearedPaths) clearNestedReads(path);
    m_nestedCleared.clear();
    m_uniqueArrays.clear();  // Re-registered by constraint setup
    m_uniqueDomains.clear();  // Likewise
    m_frozenPins.clear();  // Likewise re-added
    m_guardedDisables.clear();  // Likewise
    m_guardedVars.clear();
    m_resized.clear();  // Marked again before a solve choosing sizes
    // What was registered under the arrays clear_elem_vars() named, as they may hold other
    // objects now, so objects that were removed or replaced are not referenced. Unregistered
    // here rather than at the first clear_elem_vars() of the next call, which would also
    // unregister the members of their objects an earlier setup of that call registered by
    // another path.
    for (const std::string& arrayName : m_elemVarsCleared) {
        const std::string prefix = arrayName + ".";
        auto it = m_vars.lower_bound(prefix);
        while (it != m_vars.end() && it->first.compare(0, prefix.size(), prefix) == 0) {
            it = m_vars.erase(it);
        }
    }
    m_elemVarsCleared.clear();
    m_arraysRegistered.clear();
    m_tables.clear();
    m_tableHeads.clear();
    m_tableNames.clear();
    m_tableNeeds.clear();
    m_tableIds.clear();
    m_tablesMerged = 0;
    m_pendingTablesHash = 0;
    m_constraintTablesHash.clear();
    // Keep m_vars for class member randomization
}

void VlRandomizerState::clearAll() {
    m_fastConstraints.clear();
    m_spreadConstraints.clear();
    m_spreadAliases.clear();
    m_spreadGuards.clear();
    m_rowGuards.clear();
    m_rowGuardNames.clear();
    m_rowTargets.clear();
    m_spreadSums.clear();
    m_fastDisabled = false;
    clearConstraints();
    m_vars.clear();
    m_freeBits.clear();
    m_nonRandMembers.clear();
    m_namedMemberIds.clear();
    m_unnamedMembers.clear();
    m_enumDomains.clear();
    m_enumRanges.clear();
    m_randcVarNames.clear();
    m_randcUsedValues.clear();
    m_randcConstraintHashes.clear();
    m_randcStaticNames.clear();
}

bool VlRandomizerState::clear_elem_vars(const std::string& arrayName) {
    // Registered as "<arrayName>.<index>.<field>", and again for the objects the array holds
    // at each randomize(), as the next clearConstraints() unregisters them. Each constraint
    // setup naming the array registers it, but only the first, as the others would register
    // the same.
    return m_elemVarsCleared.emplace(arrayName).second;
}

void VlRandomizerState::markRandc(const std::string& name) { m_randcVarNames.insert(name); }

void VlRandomizerState::markRandcStatic(const std::string& name) {
    m_randcVarNames.insert(name);
    m_randcStaticNames.insert(name);
}

void VlRandomizerState::func_round_end(bool ok, const VlRandomizerState& solvedr) {
    m_funcArgRounds.clear();
    m_funcRound = m_funcRoundLast = 0;
    // A failed call leaves the values (IEEE 1800-2023 18.6.3)
    if (!ok) solvedr.setValues(m_roundValues);
    m_roundValues.clear();
    m_roundKept.clear();
}

void VlRandomizerState::func_round_start(int lastRound,
                                         std::initializer_list<FuncArgRoundSpec> argRounds) {
    m_funcArgRounds.clear();
    for (const FuncArgRoundSpec& argRound : argRounds) {
        m_funcArgRounds.push_back(
            {argRound.name, argRound.round, argRound.sizeName, "", "", false});
    }
    m_funcRound = 0;
    m_funcRoundLast = lastRound;
}

bool VlRandomizerState::func_round_next(const VlRandomizerState& solvedr) {
    // The values before the rounds, which another randomizer may have solved
    m_roundValues = solvedr.m_roundValues;
    m_roundKept = solvedr.m_roundKept;
    // Take the values now: code after the solve may randomize the variables again
    for (FuncArgRound& argRound : m_funcArgRounds) {
        if (argRound.round != m_funcRound) continue;
        // An argument of a derived class's constraint is not a variable of this object
        const auto it = solvedr.m_vars.find(argRound.name);
        if (it == solvedr.m_vars.end()) continue;
        const VlRandomVar& var = *it->second;
        std::ostringstream os;
        if (var.isArray()) {
            // The size of an array the solve sizes, and each element, of that size
            argRound.array = true;
            // Registered under the name V3SolverSmt gave
            const auto sizeIt = *argRound.sizeName ? solvedr.m_vars.find(argRound.sizeName)
                                                   : solvedr.m_vars.end();
            if (sizeIt != solvedr.m_vars.end()) {
                os << "(__Vbv (= " << sizeIt->first << ' ';
                sizeIt->second->emitConcreteValue(os, 0);
                os << "))";
                argRound.sizePin = os.str();
                os.str("");
            }
            os << "(__Vbv (and true";
            for (int j = 0; j < var.elementCount(); ++j) {
                os << " (=";
                var.emitElement(os, j);
                os << ' ';
                var.emitConcreteValue(os, j);
                os << ')';
            }
            os << "))";
        } else {
            os << "(__Vbv (= " << argRound.name << ' ';
            var.emitConcreteValue(os, 0);
            os << "))";
        }
        argRound.pin = os.str();
    }
    return ++m_funcRound <= m_funcRoundLast;
}

bool VlRandomizerState::func_args_ready(std::initializer_list<const char*> names) const {
    for (const char* const name : names) {
        for (const FuncArgRound& argRound : m_funcArgRounds) {
            if (argRound.name == name && argRound.round >= m_funcRound) return false;
        }
    }
    return true;
}

void VlRandomizerState::solveBefore(const std::string& beforeName, IData beforeLsb,
                                    IData beforeWidth, const std::string& afterName,
                                    IData afterLsb, IData afterWidth) {
    m_solveBefore.emplace_back(SolveBeforeRef{beforeName, beforeLsb, beforeWidth},
                               SolveBeforeRef{afterName, afterLsb, afterWidth});
}

const VlRandomVar* VlRandomizerState::solveBeforeVarp(const std::string& name) {
    const auto it = m_vars.find(name);
    if (it != m_vars.end()) return it->second.get();
    const auto elemIt = m_solveBeforeElems.find(name);
    if (elemIt != m_solveBeforeElems.end()) return elemIt->second.get();
    // An element "array.index...", with an index of 8 hex digits for each dimension, of an
    // array that the solver has as one variable
    std::vector<std::string> indices;
    std::string base = name;
    while (true) {
        const size_t dot = base.rfind('.');
        if (dot == std::string::npos) return nullptr;
        indices.insert(indices.begin(), base.substr(dot + 1));
        base.erase(dot);
        const auto arrIt = m_vars.find(base);
        if (arrIt == m_vars.end()
            || arrIt->second->dimension() != static_cast<int>(indices.size()))
            continue;
        // The compiler keeps an array solved before others whole (SolverScalarArrayVisitor)
        // LCOV_EXCL_START
        if (VL_UNCOVERABLE(arrIt->second->scalar()))
            VL_FATAL_MT(__FILE__, __LINE__, "randomize",
                        "Internal: Solve-before element of a scalar array");
        // LCOV_EXCL_STOP
        // An array without elements has no index widths, nor the element
        const auto firstIt = m_arr_vars.find(generateKey(base, 0));
        if (firstIt == m_arr_vars.end()) return nullptr;
        std::string term = base;
        for (size_t i = 0; i < indices.size(); ++i) {
            // Wider keys, as strings or 64-bit integers, are not named by 8 hex digits
            const size_t width = firstIt->second->m_idxWidths[i];
            if (width > 32) return nullptr;
            term = "(select " + term + " #x" + indices[i].substr(8 - width / 4) + ")";
        }
        m_solveBeforeArrays[name] = arrIt->second.get();
        m_solveBeforeArrays[term] = arrIt->second.get();  // As its variable is named
        return (m_solveBeforeElems[name]
                = std::make_shared<const VlRandomVar>(term, arrIt->second->width(), nullptr, 0,
                                                      std::numeric_limits<std::uint32_t>::max()))
            .get();
    }
}

bool VlRandomizerState::buildSolveLayers(std::vector<std::vector<std::string>>& layersr) {
    // The pairs order bits of variables and array elements, which overlap when of the same
    // variable or element, or of an array and its element. The bits of each variable or
    // element are split at the bounds of its operands into segments, each ordered, solved and
    // pinned as a variable, so a variable is pinned only after the predecessors of each of
    // its parts. The graph nodes are the segments, a start node before and an end node after
    // the segments of each variable or element, which an operand of all its bits uses, and a
    // node per pair, after its first operand and before its second. So the edges are bounded
    // by the segments and the widths of the operands of parts.
    struct Root final {
        std::string name;  // Name of the variable or array element
        const VlRandomVar* arrayp = nullptr;  // Array of an array element, else nullptr
        std::vector<IData> bounds;  // Sorted bounds of its segments
        size_t firstNode = 0;  // Node of its first segment, then of its start and end
        bool whole = false;  // Operand of all its segments, so all are ordered
    };
    std::vector<std::pair<SolveBeforeBits, SolveBeforeBits>> pairs;
    std::map<const VlRandomVar*, Root> roots;
    m_solveBeforeElems.clear();
    m_solveBeforeArrays.clear();
    for (const auto& pair : m_solveBefore) {
        SolveBeforeBits bits[2];
        const SolveBeforeRef* const refps[2] = {&pair.first, &pair.second};
        bool ok = true;
        for (int i = 0; i < 2 && ok; ++i) ok = solveBeforeBits(*refps[i], bits[i]);
        // Only consider registered variables and elements of array variables, in range
        if (!ok) continue;
        for (int i = 0; i < 2; ++i) {
            Root& root = roots[bits[i].rootp];
            root.name = refps[i]->name;
            root.arrayp = bits[i].arrayp;
            root.bounds.push_back(bits[i].lo);
            root.bounds.push_back(bits[i].hi);
        }
        pairs.emplace_back(bits[0], bits[1]);
    }
    size_t nodes = 0;
    for (auto& it : roots) {
        std::vector<IData>& bounds = it.second.bounds;
        std::sort(bounds.begin(), bounds.end());
        bounds.erase(std::unique(bounds.begin(), bounds.end()), bounds.end());
        it.second.firstNode = nodes;
        nodes += bounds.size() + 1;
    }
    const size_t pairNode0 = nodes;
    nodes += pairs.size();
    // Edges, with the number of layers the node after is at least after the node before
    std::vector<std::vector<std::pair<size_t, size_t>>> succs(nodes);
    std::vector<size_t> inDegree(nodes, 0);
    std::vector<bool> ordered(nodes, false);  // Segment of a part operand, not of a gap
    const auto addEdge = [&](size_t from, size_t to, size_t layers) {
        succs[from].emplace_back(to, layers);
        ++inDegree[to];
    };
    for (const auto& it : roots) {
        const Root& root = it.second;
        const size_t start = root.firstNode + root.bounds.size() - 1;
        for (size_t node = root.firstNode; node < start; ++node) {
            addEdge(start, node, 0);
            addEdge(node, start + 1, 0);
        }
        // An element is part of its array, which is pinned only after it
        if (!root.arrayp) continue;
        const auto arrayIt = roots.find(root.arrayp);
        if (arrayIt == roots.end()) continue;
        const Root& array = arrayIt->second;
        const size_t arrayStart = array.firstNode + array.bounds.size() - 1;
        addEdge(arrayStart, start, 0);
        addEdge(start + 1, arrayStart + 1, 0);
        for (size_t node = array.firstNode; node < arrayStart; ++node) addEdge(start + 1, node, 0);
    }
    for (size_t i = 0; i < pairs.size(); ++i) {
        for (int side = 0; side < 2; ++side) {
            const SolveBeforeBits& bits = side ? pairs[i].second : pairs[i].first;
            Root& root = roots[bits.rootp];
            const auto loIt = std::lower_bound(root.bounds.begin(), root.bounds.end(), bits.lo);
            const auto hiIt = std::lower_bound(loIt, root.bounds.end(), bits.hi);
            const size_t loNode = root.firstNode + (loIt - root.bounds.begin());
            const size_t hiNode = root.firstNode + (hiIt - root.bounds.begin());
            const size_t start = root.firstNode + root.bounds.size() - 1;
            if (loNode == root.firstNode && hiNode == start) {
                root.whole = true;
                if (side) addEdge(pairNode0 + i, start, 1);
                if (!side) addEdge(start + 1, pairNode0 + i, 0);
                continue;
            }
            for (size_t node = loNode; node < hiNode; ++node) {
                ordered[node] = true;
                if (side) addEdge(pairNode0 + i, node, 1);
                if (!side) addEdge(node, pairNode0 + i, 0);
            }
        }
    }
    // Topological order, with the layer of each node
    std::vector<size_t> layer(nodes, 0);
    std::vector<size_t> ready;
    for (size_t node = 0; node < nodes; ++node) {
        if (!inDegree[node]) ready.push_back(node);
    }
    size_t done = 0;
    while (!ready.empty()) {
        const size_t node = ready.back();
        ready.pop_back();
        ++done;
        for (const auto& edge : succs[node]) {
            layer[edge.first] = std::max(layer[edge.first], layer[node] + edge.second);
            if (!--inDegree[edge.first]) ready.push_back(edge.first);
        }
    }
    if (done < nodes) {
        VL_WARN_MT("", 0, "randomize", "Circular dependency in solve-before constraints");
        return false;
    }
    for (const auto& it : roots) {
        const Root& root = it.second;
        for (size_t i = 0; i + 1 < root.bounds.size(); ++i) {
            const size_t node = root.firstNode + i;
            if (!root.whole && !ordered[node]) continue;
            const IData lo = root.bounds[i];
            const IData hi = root.bounds[i + 1];
            std::string name = root.name;
            if (lo || hi != static_cast<IData>(it.first->width())) {
                name = "((_ extract " + std::to_string(hi - 1) + " " + std::to_string(lo) + ") "
                       + it.first->name() + ")";
                m_solveBeforeElems[name] = std::make_shared<const VlRandomVar>(
                    name, static_cast<int>(hi - lo), nullptr, 0,
                    std::numeric_limits<std::uint32_t>::max());
            }
            if (layersr.size() <= layer[node]) layersr.resize(layer[node] + 1);
            layersr[layer[node]].push_back(name);
        }
    }
    for (auto& names : layersr) std::sort(names.begin(), names.end());
    return true;
}

bool VlRandomizerState::solveBeforeBits(const SolveBeforeRef& ref, SolveBeforeBits& bitsr) {
    bitsr.rootp = solveBeforeVarp(ref.name);
    if (!bitsr.rootp) return false;
    const auto arrayIt = m_solveBeforeArrays.find(ref.name);
    bitsr.arrayp = arrayIt == m_solveBeforeArrays.end() ? nullptr : arrayIt->second;
    const IData varWidth = bitsr.rootp->width();
    if (!ref.width) {
        bitsr.lo = 0;
        bitsr.hi = varWidth;
        return true;
    }
    // A select by a variable index can be out of range
    if (ref.lsb >= varWidth || ref.width > varWidth - ref.lsb) return false;
    bitsr.lo = ref.lsb;
    bitsr.hi = ref.lsb + ref.width;
    return true;
}

// Whether a term multiplies, divides or takes the remainder of two operands neither of
// which is a literal. Either logic is sound, so a term this misreads only costs speed.
static bool smtHasNonlinear(const std::string& term) {
    for (const char* const opp :
         {"(bvmul ", "(bvudiv ", "(bvurem ", "(bvsdiv ", "(bvsrem ", "(bvsmod "}) {
        const std::string op{opp};
        for (size_t pos = term.find(op); pos != std::string::npos; pos = term.find(op, pos + 1)) {
            size_t i = pos + op.size();
            if (term[i] == '#') continue;
            // Past the first operand, an atom or a parenthesized term, to the second
            for (int depth = 0; i < term.size() && (depth || term[i] != ' '); ++i) {
                if (term[i] == '(') ++depth;
                if (term[i] == ')') --depth;
            }
            if (i + 1 < term.size() && term[i + 1] != '#') return true;
        }
    }
    return false;
}

// Whether a term has an operation bit-blasting solves many times slower than z3's SMT core:
// a product wider than bitBlastWidthMax bits, the width of its literal operand, or of no
// literal operand; a quotient or remainder other than an unsigned one by a power of two, which
// is a shift; or a shift by an amount that is not a literal. Either logic is sound, so a term
// this misreads only costs speed.
static bool smtBitBlastCostly(const std::string& term) {
    // The width of the literal at i, 0 if none is there
    const auto literalWidth = [&term](size_t i) -> size_t {
        if (i >= term.size()) return 0;
        if (term.compare(i, 2, "#x") == 0 || term.compare(i, 2, "#b") == 0) {
            size_t j = i + 2;
            while (j < term.size() && std::isxdigit(static_cast<unsigned char>(term[j]))) ++j;
            return (j - i - 2) * (term[i + 1] == 'x' ? 4 : 1);
        }
        if (term.compare(i, 5, "(_ bv") != 0) return 0;
        // Past the value, to the width
        const size_t space = term.find(' ', i + 5);
        if (space == std::string::npos) return 0;
        size_t width = 0;
        for (size_t j = space + 1;
             j < term.size() && std::isdigit(static_cast<unsigned char>(term[j])); ++j) {
            width = width * 10 + (term[j] - '0');
        }
        return width;
    };
    // Past the first operand at i, an atom or a parenthesized term, to the second
    const auto secondAt = [&term](size_t i) {
        for (int depth = 0; i < term.size() && (depth || term[i] != ' '); ++i) {
            if (term[i] == '(') ++depth;
            if (term[i] == ')') --depth;
        }
        return i + 1;
    };
    // Whether the literal at i has one bit set
    const auto powerOfTwo = [&term](size_t i) {
        int ones = 0;
        const bool hex = term[i + 1] == 'x';
        for (size_t j = i + 2;
             j < term.size() && std::isxdigit(static_cast<unsigned char>(term[j])); ++j) {
            const int digit = std::isdigit(static_cast<unsigned char>(term[j]))
                                  ? term[j] - '0'
                                  : std::tolower(static_cast<unsigned char>(term[j])) - 'a' + 10;
            for (int bits = hex ? digit : digit != 0; bits; bits &= bits - 1) ++ones;
        }
        return ones == 1;
    };
    {
        const std::string op{"(bvmul "};
        for (size_t pos = term.find(op); pos != std::string::npos; pos = term.find(op, pos + 1)) {
            const size_t i = pos + op.size();
            size_t width = literalWidth(i);
            if (!width) width = literalWidth(secondAt(i));
            if (!width || width > bitBlastWidthMax) return true;
        }
    }
    for (const char* const opp : {"(bvudiv ", "(bvurem ", "(bvsdiv ", "(bvsrem ", "(bvsmod "}) {
        const std::string op{opp};
        const bool isUnsigned = op[3] == 'u';
        for (size_t pos = term.find(op); pos != std::string::npos; pos = term.find(op, pos + 1)) {
            const size_t j = secondAt(pos + op.size());
            if (!isUnsigned || term.compare(j, 1, "#") != 0 || !literalWidth(j)
                || !powerOfTwo(j)) {
                return true;
            }
        }
    }
    for (const char* const opp : {"(bvshl ", "(bvlshr ", "(bvashr "}) {
        const std::string op{opp};
        for (size_t pos = term.find(op); pos != std::string::npos; pos = term.find(op, pos + 1)) {
            if (!literalWidth(secondAt(pos + op.size()))) return true;
        }
    }
    return false;
}

bool VlRandomizerState::tablesNeed(uint8_t needs) const {
    for (const uint8_t tableNeeds : m_tableNeeds) {
        if (tableNeeds & needs) return true;
    }
    return false;
}

const char* VlRandomizerState::solverLogic() const {
    if (usesConstArrays()) return "ALL";
    // Without arrays, QF_BV lets z3 answer the incremental checks of the sampling with
    // its bit-blasting SAT solver, which is several times faster than the SMT core it
    // uses for QF_ABV, but many times slower once a product or quotient of variables has
    // to be inverted. Phased solves take it only where z3's SMT core finds them hard
    // (phasedLogic, solvePhases).
    for (const auto& var : m_vars) {
        if (var.second->dimension() > 0 && !var.second->scalar()) return "QF_ABV";
    }
    // A constraint may hold an array term of its own, such as an array literal, also in a
    // table it calls
    if (tablesNeed(TABLE_ARRAY_TERMS)) return "QF_ABV";
    for (const auto* const constraintsp : {&m_constraints, &m_softConstraints, &m_distPicks}) {
        for (const std::string& constraint : *constraintsp) {
            if (constraint.find("(Array ") != std::string::npos) return "QF_ABV";
            if (smtHasNonlinear(constraint)) return "QF_ABV";
        }
    }
    return "QF_BV";
}

size_t VlRandomizerState::phasedProbeKey() const {
    // Of the constraints by their places, not their values, which may change from call to call
    size_t key = 0;
    const auto mix = [&key](size_t h) { key ^= h + 0x9e3779b9 + (key << 6) + (key >> 2); };
    for (const std::string& line : m_constraints_line) mix(std::hash<std::string>{}(line));
    for (const auto& var : m_vars) mix(std::hash<std::string>{}(var.first));
    mix(m_softConstraints.size());
    return key;
}

const char* VlRandomizerState::phasedLogic(const std::vector<std::vector<std::string>>& layers) {
    if (usesConstArrays()) return "ALL";
    for (const auto& var : m_vars) {
        if (var.second->dimension() == 0) continue;
        if (!var.second->hasMatchingElements(m_arr_vars, var.second->name())) return "ALL";
    }
    if (std::strcmp(solverLogic(), "QF_BV") != 0) return "QF_ABV";
    // QF_BV may be taken, as without layers, but not with an operation bit-blasting solves
    // slowly, nor with a layer before the last of so many terms that a random parity spreads
    // it (solvePhaseValues), as those XOR rounds solve slower with QF_BV. Whether it is
    // taken, solvePhases decides.
    for (const auto* const constraintsp : {&m_constraints, &m_softConstraints, &m_distPicks}) {
        for (const std::string& constraint : *constraintsp) {
            if (smtBitBlastCostly(constraint)) return "QF_ABV";
        }
    }
    for (size_t i = 0; i + 1 < layers.size(); ++i) {
        size_t terms = 0;
        for (const std::string& name : layers[i]) terms += solveBeforeVarp(name)->elementCount();
        if (terms > static_cast<size_t>(diversityLayerTerms)) return "QF_ABV";
    }
    return "QF_BV";
}

bool VlRandomizerState::nextPhased(VlRNG& rngr, VlSolverSession& sess,
                                   const std::vector<std::string>& uniqueExprs)
    VL_REQUIRES(sess.m_mutex) {
    // Solve layer by layer with ALL constraints, pinning earlier layers
    std::vector<std::vector<std::string>> layers;
    if (!buildSolveLayers(layers)) return false;

    // No layers means no solve_before pair survived
    if (layers.empty()) return nextFlat(rngr, sess, uniqueExprs);

    bool ok = false;
    m_aliasesOn = true;
    {
        VlSolverTxn txn{sess};
        if (txn.ok()) ok = solvePhases(rngr, sess, layers, uniqueExprs);
    }
    // Unsatisfied constraints are reported as by nextFlat, in a session of their own, as the
    // phases' session holds assertions
    if (!ok && m_unsat && !m_quietUnsat) {
        VlSolverTxn txn{sess};
        if (txn.ok()) reportUnsatSetup(sess, uniqueExprs);
    }
    m_aliasesOn = false;
    return ok;
}

bool VlRandomizerState::solvePhases(VlRNG& rngr, VlSolverSession& sess,
                                    const std::vector<std::vector<std::string>>& layers,
                                    const std::vector<std::string>& uniqueExprs)
    VL_REQUIRES(sess.m_mutex) {
    std::iostream& os = sess.os();
    m_randcSuppressed.clear();
    // Set by the first phase's relaxation, for this solve only
    VL_RESTORER(m_relaxKeep);
    m_relaxKeep = false;
    std::map<std::string, std::string> solvedValues;  // varName -> SMT value literal
    const char* logicp = phasedLogic(layers);
    // The final phase also solves the variables outside every solve...before pair
    std::vector<std::string> finalVars = layers.back();
    if (!solverSamples()) {
        std::unordered_set<std::string> layered;
        for (const std::vector<std::string>& layer : layers)
            layered.insert(layer.begin(), layer.end());
        for (const auto& var : m_vars) {
            if (!layered.count(var.first)) finalVars.push_back(var.first);
        }
    }
    // A phase whose variables are all scalars is sampled from a base kept from the previous
    // phase (see sampleLayer). One that is not sampled, as sampling took nothing for it or
    // would rarely take anything, is solved in a scope of the kept base when its values are
    // spread, as building the base again would pay again the relaxation and first check of
    // all the constraints, most of a call when they are many. A phase with an array, one
    // whose values are not spread, and the phase after a phase that kept no base build a
    // fresh base as before.
    bool keepBase = false;
    bool rebuild = false;  // Sampling took no assignment, so do not sample this phase again
    bool scopeFailed = false;  // A scope of the kept base had no model: build afresh instead
    std::vector<std::string> bounded;  // uniqueExprs and the sizes kept, if any
    bool sizesKept = false;  // The first build chose them
    const auto emitPhase = [&]() {
        emitSetLogic(os, logicp, usesConstArrays());
        emitDefines(os);
        emitDeclares(os, false);
        for (const auto& entry : solvedValues) {
            os << "(assert (= " << entry.first << " " << entry.second << "))\n";
        }
        emitAsserts(os, bounded.empty() ? uniqueExprs : bounded, false);
    };
    // A solve QF_BV can take, takes it only if z3's SMT core, which solves phases faster in
    // general, finds its first check hard: past phasedProbeLimit, a bound of work, not time.
    // The check is made once for all the objects of these constraints, if they are many;
    // another solver keeps QF_ABV.
    if (!std::strcmp(logicp, "QF_BV")) {
        logicp = "QF_ABV";
        if (sess.m_isZ3 && !persists(sess)
            && m_constraints.size() + m_softConstraints.size() >= phasedProbeMin) {
            const size_t key = phasedProbeKey();
            bool bv = false;
            if (!s_phasedLogics.find(key, bv)) {
                sess.leaveBase();
                os << "; phased logic probe\n";
                emitPhase();
                sess.push();
                const VlSolverStatus status = [&]() VL_REQUIRES(sess.m_mutex) {
                    const VlSolverLimit limited{sess, phasedProbeLimit};
                    os << "(check-sat)\n";
                    return sess.readStatus();
                }();
                if (status == VlSolverStatus::FAIL) return false;
                bv = status == VlSolverStatus::UNKNOWN;
                s_phasedLogics.add(key, bv);
                sess.restart();
            }
            if (bv) {
                os << "; phased logic QF_BV\n";
                logicp = "QF_BV";
            }
        }
    }
    bool restarted = false;  // This phase restarted the exhausted randc cycles
    // The final phase writes the model, spread with the earlier layers' variables fixed
    size_t phase = 0;
    const auto solveFinal = [&]() VL_REQUIRES(sess.m_mutex) {
        if (!applyModel(sess)) return false;
        if (spreads()) {
            // Limited by spreadTerms
            const VlSolverOptional optional{sess};
            std::set<std::string> fixed;  // Variables of the earlier layers
            for (size_t i = 0; i < phase; ++i) fixed.insert(layers[i].begin(), layers[i].end());
            sess.holdReplies(true);
            solveDiversity(rngr, sess, &fixed);
            sess.holdReplies(false);
            m_spreadFailed |= sess.failed();
        }
        return true;
    };

    bool built = false;  // A phase was checked, so a later one's values of others may not hold
    // What unlimitedSession builds the session again with, the phase's build given it
    RelaxLift lift;
    while (true) {
        const bool isFinalPhase = (phase == layers.size() - 1);
        const std::vector<std::string>& phaseVars = isFinalPhase ? finalVars : layers[phase];
        // A layer of values a solve of sizes chose, which every phase keeps as soft constraints,
        // is not solved again: its values are those unless the constraints rule them out
        if (!isFinalPhase && layerKept(phaseVars)) {
            ++phase;
            continue;
        }
        // The solver sampler seeds each phase, so it always rebuilds
        const bool scalars = !solverSamples() && !layerHasArray(phaseVars);
        const bool sampled = scalars && !rebuild && sampleWorthwhile(phaseVars);
        const bool scoped = scalars && !sampled && spreads() && !scopeFailed;
        // Also after a check cut short, which restart() starts the session again for
        if (keepBase && ((!sampled && !scoped) || sess.cut())) {
            sess.restart();
            keepBase = false;
        }
        // A kept base with the previous layer's sampled pins has a model by construction
        const bool reused = keepBase;
        bool excluded = false;  // The base built has randc exclusions

        // The final phase solves the variables outside every layer too
        const FreeElements free = isFinalPhase ? freeElements() : FreeElements{};
        // The seed, drawn once, as the base may be built again (see relaxRebuilt), also by
        // unlimitedSession after the build
        std::ostringstream seed;
        const auto emitBase = [&]() VL_REQUIRES(sess.m_mutex) {
            const bool persisting = persists(sess);
            if (persisting) {
                emitOverBase(sess, logicp, usesConstArrays());
            } else {
                sess.leaveBase();
                // Every phase's variables are spread (solvePhaseValues, solveDiversity)
                emitSessionOptions(os, spreads() || !free.empty());
                if (!spreads()) os << seed.str();
                emitPhase();
            }
            if (persisting) {
                for (const auto& entry : solvedValues) {
                    os << "(assert (= " << entry.first << " " << entry.second << "))\n";
                }
                emitExtraAsserts(os, bounded.empty() ? uniqueExprs : bounded);
            }

            // Randc: exclude previously used values
            excluded = emitRandcExclusions(os);
        };
        if (!keepBase) {
            if (!persists(sess) && !spreads()) emitSolverSeed(seed, rngr);
            emitBase();

            // Soft constraints participate in every phase, priority-ordered. A relaxation
            // that succeeded settled every check, so the kept selection stays maximal under
            // this phase's pins.
            // Randc exclusions apply only to a randc a constraint names; the pins of the phases
            // before need not count: the first phase relaxes the softs, the later ones assert its
            // selection, but for a phase that restarts a randc cycle, which a constraint names
            const bool hasHard = !m_constraints.empty() || !uniqueExprs.empty();
            if (relaxSoftConstraints(sess, emitBase, hasHard, false, lift)
                != VlSolverStatus::SAT) {
                return false;
            }
            // The sizes kept, chosen by the first build, are asserted by the later ones
            if (!sizesKept) {
                sizesKept = true;
                if (!boundSizes(sess, uniqueExprs, bounded, lift, emitBase)) return false;
            }
            keepBase = sampled || scoped;
        }

        // Initial check-sat WITHOUT diversity (guaranteed sat if constraints are consistent)
        if (!reused) {
            const VlSolverStatus status = checkFree(rngr, sess, free, lift, emitBase);
            if (status != VlSolverStatus::SAT) {
                // Of the first phase checked, which no value of another phase pins, the
                // constraints are unsatisfied, as nextFlat finds them
                if (status == VlSolverStatus::UNSAT && !built && (!excluded || restarted)) {
                    m_unsat = true;
                }
                if (status != VlSolverStatus::UNSAT || !excluded || restarted) return false;
                // Built again with the exhausted randc cycles restarted, as nextFlat does
                sess.reset();
                emitSessionOptions(os, true);
                emitPhase();
                if (!restartExhaustedRandc(sess)) return false;
                restarted = true;
                keepBase = false;
                // With the exclusions changed, the softs are relaxed again
                m_relaxKeep = false;
                continue;
            }
        }
        built = true;
        // The softs a phase kept, once its constraints hold, hold in the solution whose values
        // pin the later phases, and those it dropped still conflict under their pins, which
        // add constraints, while the randc exclusions stay as they are: the later phases assert
        // the same selection, unchecked
        m_relaxKeep = true;

        std::map<std::string, std::string> layerValues;
        // Checks without a limit follow over the kept base (see relaxSoftConstraints)
        if (keepBase) unlimitedSession(sess, lift);
        if (keepBase && sampled) {
            const VlSolverStatus status
                = sampleLayer(sess, rngr, phaseVars, isFinalPhase ? nullptr : &layerValues);
            rebuild = status == VlSolverStatus::UNSAT || status == VlSolverStatus::UNKNOWN;
            if (rebuild) continue;
            if (status != VlSolverStatus::SAT) return false;
        } else if (keepBase) {
            // In a scope, which the checks spreading the values leave the base as it was in;
            // checked again in it, as a model need not outlast the push
            sess.push();
            os << "(check-sat)\n";
            const VlSolverStatus status = sess.readStatus();
            if (status != VlSolverStatus::SAT) {
                if (status != VlSolverStatus::UNSAT && status != VlSolverStatus::UNKNOWN) {
                    return false;
                }
                sess.pop();
                scopeFailed = true;
                rebuild = true;
                continue;
            }
            if (isFinalPhase) {
                if (!solveFinal()) return false;
                break;
            }
            if (!solvePhaseValues(sess, rngr, layers[phase], layerValues)) return false;
            sess.pop();
        } else if (isFinalPhase) {
            if (!solveFinal()) return false;
        } else if (!solvePhaseValues(sess, rngr, layers[phase], layerValues)) {
            return false;
        }
        rebuild = false;
        if (isFinalPhase) break;

        for (const auto& entry : layerValues) {
            if (keepBase) os << "(assert (= " << entry.first << " " << entry.second << "))\n";
            solvedValues.emplace(entry);
        }
        if (!keepBase) sess.restart();
        ++phase;
        restarted = false;
    }

    // A solve of sizes chose the variables of the layers before the last as their order asks,
    // which the final solve keeps rather than choosing them again with the sizes fixed (IEEE
    // 1800-2023 18.5.9)
    if (m_sizeSolve) {
        m_sizeLayerCall = VlRandomizeCall::stamp();
        for (const auto& entry : solvedValues) {
            const auto it = m_vars.find(entry.first);
            if (it == m_vars.end() || it->second->dimension()) continue;
            m_sizeLayerValues.emplace(entry);
        }
    }
    // Record solved randc values for future exclusion
    recordRandcValues();
    return true;
}

bool VlRandomizerState::layerKept(const std::vector<std::string>& layerVars) {
    if (m_keptLayerVars.empty()) return false;
    for (const std::string& name : layerVars) {
        if (!m_keptLayerVars.count(solveBeforeVarp(name)->name())) return false;
    }
    return true;
}

bool VlRandomizerState::layerHasArray(const std::vector<std::string>& layerVars) {
    for (const std::string& name : layerVars) {
        if (solveBeforeVarp(name)->dimension() > 0) return true;
    }
    return false;
}

// Sampling a phase pays up to phaseSampleTries solver checks before a rebuild, so once a
// phase has had that many trials, it is rebuilt directly while they were satisfiable less
// than once per phaseSampleTries. As the constraints can change between calls, such a phase
// is sampled again after phaseSampleRetry calls without trials, and the counts are halved
// whenever they reach phaseSampleWindow trials, so that recent trials weigh the most. The counts
// restart with a reseed, so a result still depends only on the object's random state.
bool VlRandomizerState::sampleWorthwhile(const std::vector<std::string>& phaseVars) {
    PhaseSampleStats& stats = m_phaseSampleStats[phaseVars.front()];
    if (stats.tries < phaseSampleTries || stats.accepts * phaseSampleTries >= stats.tries) {
        return true;
    }
    if (++stats.skips <= phaseSampleRetry) return false;
    stats = PhaseSampleStats{};
    return true;
}

// Sample a phase's scalars from the kept base, in scopes that leave the base unchanged.
// A solver started fresh for each phase varies its model with the pins, but a kept solver
// returns models near its last one, so the variation must come from the constraints sent.
// Up to phaseSampleTries uniformly random assignments of the variables are tried, each value
// of the ranges of its variable spreading would tie it to (fastTargets), a superset of the
// values it may take; given that one is satisfiable, the first such is uniform over the
// feasible assignments (rejection sampling). An intermediate phase takes the assignment into
// valuesp; the final phase writes the model to the variables. Returns SAT when an assignment was
// taken, UNSAT or UNKNOWN when none was, and FAIL when a reply was unusable.
VlSolverStatus VlRandomizerState::sampleLayer(VlSolverSession& sess, VlRNG& rngr,
                                              const std::vector<std::string>& phaseVars,
                                              std::map<std::string, std::string>* const valuesp)
    VL_REQUIRES(sess.m_mutex) {
    std::iostream& os = sess.os();
    PhaseSampleStats& stats = m_phaseSampleStats[phaseVars.front()];
    std::unordered_map<const void*, FastTarget> targets;
    fastTargets(targets, true, nullptr);
    std::vector<std::string> trial(phaseVars.size());
    std::vector<IData> words;
    for (int i = 0; i < phaseSampleTries; ++i) {
        sess.push();
        for (size_t v = 0; v < phaseVars.size(); ++v) {
            // A variable, a segment of one, or an array element
            const VlRandomVar* const varp = solveBeforeVarp(phaseVars[v]);
            const int width = varp->width();
            words.resize(VL_WORDS_I(width));
            const auto targetIt = targets.find(varp->VlRandomVar::datap(0));
            if (targetIt != targets.end() && targetIt->second.width == width) {
                const QData value = fastTargetValue(rngr, targetIt->second);
                std::fill(words.begin(), words.end(), 0);
                words[0] = static_cast<IData>(value);
                if (width > VL_IDATASIZE) words[1] = static_cast<IData>(value >> VL_IDATASIZE);
            } else {
                for (IData& word : words) word = VL_RANDOM_RNG_I(rngr);
            }
            std::string& literal = trial[v];
            literal.reserve(width + 2);
            literal = "#b";
            for (int b = width - 1; b >= 0; --b) {
                literal += VL_BITISSET_I(words[VL_BITWORD_I(b)], b) ? '1' : '0';
            }
            os << "(assert (= " << varp->name() << ' ' << literal << "))\n";
        }
        os << "(check-sat)\n";
        VlSolverStatus status = sess.readStatus();
        if (++stats.tries == phaseSampleWindow) {
            stats.tries /= 2;
            stats.accepts /= 2;
        }
        if (status == VlSolverStatus::SAT) {
            ++stats.accepts;
            if (!valuesp && !applyModel(sess)) status = VlSolverStatus::FAIL;
        }
        sess.pop();
        if (status != VlSolverStatus::UNSAT) {
            if (status == VlSolverStatus::SAT && valuesp) {
                for (size_t v = 0; v < phaseVars.size(); ++v) {
                    (*valuesp)[solveBeforeVarp(phaseVars[v])->name()] = trial[v];
                }
            }
            return status;
        }
    }
    return VlSolverStatus::UNSAT;
}

// Intermediate phase: extract this layer's values, then optionally try one diversity round
bool VlRandomizerState::solvePhaseValues(VlSolverSession& sess, VlRNG& rngr,
                                         const std::vector<std::string>& layerVars,
                                         std::map<std::string, std::string>& solvedValuesr)
    VL_REQUIRES(sess.m_mutex) {
    std::iostream& os = sess.os();
    std::ostringstream terms;  // The terms each (get-value) asks for
    // A phase can hold an array, whose elements are all asked, and some of its elements by
    // name; each term is asked once, as first written, since a reply answers each term once
    std::unordered_set<std::string> asked;  // Keys of the terms asked
    const auto ask = [&](const std::string& text, const char* separator) {
        std::istringstream tis{text};
        for (std::string term; !(term = readSMTTerm(tis)).empty();) {
            std::string key;
            (void)phaseTermKey(term, key);  // Built from the registered variables, so found
            if (asked.emplace(key).second) terms << term << separator;
        }
    };
    std::vector<const VlRandomVar*> sized;  // Arrays pinned by element up to their size
    for (const auto& varName : layerVars) {
        const VlRandomVar* const varp = solveBeforeVarp(varName);
        if (varp->dimension() > 0) {
            auto arrVarsp = std::make_shared<const ArrayInfoMap>(m_arr_vars);
            varp->setArrayInfo(arrVarsp);
            // Enumerable arrays: query each element for a QF_ABV-safe pin.
            if (varp->hasMatchingElements(m_arr_vars, varp->name())) {
                std::ostringstream elems;
                varp->emitGetValue(elems);
                ask(elems.str(), "");
                continue;
            }
            // A solver need not take back its own model of a whole array (cvc5 rejects the
            // constant array in it), so one of a solved size is pinned by element instead,
            // in time linear in the size, which its resize allocates anyway
            if (sizeVarp(*varp)) {
                sized.push_back(varp);
                continue;
            }
        }
        ask(varp->name(), " ");
    }
    const std::string fixedTerms = terms.str();  // All but the elements of sized arrays
    // The sizes of the sized arrays in the current model, and their elements up to them, in
    // valuesr; false if a reply is unusable. Both are pinned, so that a later phase can
    // neither pick another size nor leave elements free.
    const auto readSized = [&](std::map<std::string, std::string>& valuesr) VL_REQUIRES(
                               sess.m_mutex) {
        if (sized.empty()) return true;
        std::ostringstream sizeTerms;
        for (const VlRandomVar* const varp : sized) {
            sizeTerms << sizeVarp(*varp)->name() << ' ';
        }
        os << "(get-value (" << sizeTerms.str() << "))\n";
        if (!readPhaseValues(sess, sizeTerms.str(), valuesr)) return false;
        std::ostringstream elems;
        elems << std::hex << std::setfill('0');
        for (const VlRandomVar* const varp : sized) {
            const VlRandomVar* const sizep = sizeVarp(*varp);
            std::vector<EData> words(VL_WORDS_I(sizep->width()), 0);
            parseSMTNum(sizep->width(), WDataOutP::external(words.data()), valuesr[sizep->name()]);
            for (EData j = 0; j < words[0]; ++j) {
                elems << "(select " << varp->name() << " #x" << std::setw(8) << j << ")";
            }
        }
        // Arrays of size 0 leave no element to ask for
        if (elems.str().empty()) return true;
        os << "(get-value (" << elems.str() << "))\n";
        return readPhaseValues(sess, elems.str(), valuesr);
    };
    // Get baseline values (deterministic, always valid)
    std::map<std::string, std::string> values;
    if (!fixedTerms.empty()) {
        os << "(get-value (" << fixedTerms << "))\n";
        if (!readPhaseValues(sess, fixedTerms, values)) return false;
    }
    if (!readSized(values)) return false;

    // Spread a layer of few terms, its own variables and the sizes of its sized arrays, as the
    // final phase spreads its variables, rather than leave its values to the solver. A tie
    // that conflicts is split down to bits, so a range that is not a power of two still leans
    // to the solver's choice (a residual), unless the variable's range constraints give its
    // first tie (fastTargets). A layer of more terms first takes values satisfying one random
    // parity over its bits, which stand if its checks run out before it is spread. One of still
    // more keeps them: spreading it would cost a check or more per term, many times the solve
    // itself on a slow solver, and the solver's choice within the parity remains (a residual
    // too). The values are then read again, with the elements up to the sizes.
    if (spreads()) {
        // The baseline values read, the call can do without these checks
        const VlSolverOptional optional{sess};
        const VlSolverLimit bound{sess, boundedLimit()};
        sess.holdReplies(true);
        std::vector<PinTerm> spread;
        // A layer can hold an array and some of its elements by name: each element is spread
        // once, as first written
        std::unordered_set<std::string> spreadTexts;
        const auto add = [&](const VlRandomVar* varp) {
            // Nor one with rand_mode off, which keeps its value (IEEE 1800-2023 18.8)
            if (isFrozenVar(varp->name(), *varp)) return;
            const int width = varp->width();
            for (int j = 0; j < varp->elementCount(); ++j) {
                std::ostringstream text;
                varp->emitElement(text, j);
                if (!spreadTexts.insert(text.str()).second) continue;
                spread.push_back({varp, j, 0, width, static_cast<int>(spread.size())});
            }
        };
        for (const auto& varName : layerVars) {
            const VlRandomVar* const varp = solveBeforeVarp(varName);
            if (std::find(sized.begin(), sized.end(), varp) == sized.end()) add(varp);
        }
        for (const VlRandomVar* const varp : sized) add(sizeVarp(*varp));
        // The values of the current model
        const auto readAgain = [&]() VL_REQUIRES(sess.m_mutex) {
            // An unusable reply leaves the values read before
            std::map<std::string, std::string> rechecked;
            bool read = false;
            if (fixedTerms.empty()) {
                read = readSized(rechecked);
            } else {
                os << "(get-value (" << fixedTerms << "))\n";
                read = readPhaseValues(sess, fixedTerms, rechecked) && readSized(rechecked);
            }
            if (read) {
                values.swap(rechecked);
            } else {
                m_spreadFailed = true;
            }
        };
        // Whether the spreading may not end, or not be made
        const bool large = spread.size() > static_cast<size_t>(diversityLayerTerms);
        bool spreadable = spread.size() <= static_cast<size_t>(diversityLayerTermsMax);
        // Not of a round of refineUnique, which takes one check
        DistPause* const pausep = large && spreadable && !m_uniqueLazy
                                      ? &distPauses().layers[layerVars.front()]
                                      : nullptr;
        if (pausep && pausep->skips) {
            --pausep->skips;
            spreadable = false;
        }
        bool unanswered = false;  // Whether a command may be unanswered
        bool cut = false;  // A check was cut short, or failed, so no other is made
        if (large) {
            // Scoped to this layer's own vars -- see randomConstraint's comment -- and the
            // sizes of its sized arrays
            std::vector<std::string> hashVars = layerVars;
            for (const VlRandomVar* const varp : sized) {
                hashVars.push_back(sizeVarp(*varp)->name());
            }
            // In a scope if the layer is then spread, which it does not constrain
            if (spreadable) sess.push();
            os << "(assert ";
            randomConstraint(os, rngr, _VL_SOLVER_HASH_LEN, &hashVars);
            os << ")\n(check-sat)\n";
            const VlSolverStatus status = sess.readStatus();
            if (status == VlSolverStatus::SAT) readAgain();
            if (spreadable) sess.pop();
            unanswered = status == VlSolverStatus::FAIL;
            cut = status != VlSolverStatus::SAT && status != VlSolverStatus::UNSAT;
        }
        if (spreadable && !cut) {
            SpreadEnd end = SpreadEnd::ENDED;
            const bool diverse
                = spreadTerms(rngr, sess, std::move(spread), nullptr, large ? &end : nullptr);
            // If it did not end, it may have spread little, so less than the parity
            if (diverse && end == SpreadEnd::ENDED) readAgain();
            // Twice in a row, as one call can have other constraints than those after it
            if (pausep) {
                const bool again = pausep->vain;
                pausep->vain = end == SpreadEnd::RAN_OUT;
                pausep->length = !again || !pausep->vain ? 0
                                 : pausep->length ? std::min(2 * pausep->length, distPauseMax)
                                                  : distPauseMin;
                pausep->skips = pausep->length;
            }
            unanswered = !diverse;
        }
        if (unanswered) {
            // Only the diversity commands can be unanswered, and the next phase starts afresh
            // or out of their scope, so get back in step here and keep the values read
            m_spreadFailed |= sess.failed();
            sess.resync();
        }
        sess.holdReplies(false);
    }
    for (const auto& entry : values) solvedValuesr[entry.first] = entry.second;
    return true;
}

bool VlRandomizerState::readPhaseValues(VlSolverSession& sess, const std::string& terms,
                                        std::map<std::string, std::string>& solvedValuesr)
    VL_REQUIRES(sess.m_mutex) {
    std::string reply;
    if (!sess.readSExpr(reply)) return false;
    if (isSolverError(reply)) {
        sess.warnReply(reply);
        return false;
    }
    std::istringstream is{reply};
    return parsePhaseValues(is, terms, solvedValuesr);
}

// The key of a part of a variable or element, ((_ extract H L) <term>), parsed whatever the
// whitespace between its tokens: as buildSolveLayers names it, single-spaced, with each index
// in hex of its width, the notation solveBeforeVarp names an element by. Empty for any other
// term; an index of another width or form stays as answered, for the match to reject.
std::string VlRandomizerState::partTermKey(const std::string& term) const {
    // Only a term opening with two '(' can be one: names and selects skip the parse
    const size_t open = term.find_first_not_of(" \t\r\n");
    const size_t inner
        = open == std::string::npos ? open : term.find_first_not_of(" \t\r\n", open + 1);
    if (inner == std::string::npos || term[open] != '(' || term[inner] != '(') return "";
    std::istringstream is{term};
    is.ignore(static_cast<std::streamsize>(open + 1));
    const std::string indexed = readSMTTerm(is);
    const std::string operand = readSMTTerm(is);
    std::string close;
    std::getline(is >> std::ws, close);
    if (close != ")" || indexed.size() < 2) return "";
    std::istringstream its{indexed.substr(1, indexed.size() - 2)};
    std::string under, op, hi, lo, extra;
    its >> under >> op >> hi >> lo;
    if (under != "_" || op != "extract" || lo.empty() || its >> extra) return "";
    std::vector<std::string> indices;
    const std::string base = parseSelect(operand, indices);
    const auto firstIt = m_arr_vars.find(generateKey(base, 0));
    std::string select = base;
    for (size_t i = 0; i < indices.size(); ++i) {
        const size_t width = firstIt != m_arr_vars.end() && i < firstIt->second->m_idxWidths.size()
                                 ? firstIt->second->m_idxWidths[i]
                                 : 0;
        std::string index = indices[i];
        smtIndexedToBinary(index, static_cast<int>(width));
        if (width && width <= 32 && !(width % 4) && validSMTNum(index)
            && smtNumWidth(index) == width) {
            IData value = 0;
            parseSMTNum(static_cast<int>(width), WDataOutP::external(&value), index);
            std::ostringstream hex;
            hex << "#x" << std::hex << std::setfill('0') << std::setw(width / 4) << value;
            index = hex.str();
        }
        select = "(select " + select + " " + index + ")";
    }
    return "((_ extract " + hi + " " + lo + ") " + select + ")";
}

// The variable or element a phase term names, by its key; the key is what parseModel names
// it, so a term the solver writes in another notation still matches
const VlRandomVar* VlRandomizerState::phaseTermKey(const std::string& term,
                                                   std::string& keyr) const {
    // A part of a variable solved before another is named by its own term, as asked
    const std::string partKey = partTermKey(term);
    if (!partKey.empty()) {
        keyr = partKey;
        const auto it = m_solveBeforeElems.find(keyr);
        return it == m_solveBeforeElems.end() ? nullptr : it->second.get();
    }
    // Not of a scalar array's element: the elements solved in an earlier phase are of
    // arrays named in solve-before, which the compiler keeps whole
    std::vector<std::string> indices;
    const std::string name = parseSelect(term, indices);
    const auto it = m_vars.find(name);
    if (it == m_vars.end()) return nullptr;
    std::string key = name;  // A scalar, or an array pinned whole
    // Pins go back to the solver, so their indices are portable literals too
    for (const std::string& index : indices) {
        if (index.compare(0, 2, "#h") == 0 || index.compare(0, 2, "#o") == 0) return nullptr;
    }
    if (!indices.empty() && !elementName(*it->second, indices, key)) return nullptr;
    keyr = key;
    return it->second.get();
}

// Reads ((term value) ...) answering the (get-value) of terms into solvedValuesr, the
// value of each term to pin in the later phases. The values go back to the solver, so the
// reply is applied only if it answers each term once with a value of the term's sort.
bool VlRandomizerState::parsePhaseValues(std::istream& is, const std::string& terms,
                                         std::map<std::string, std::string>& solvedValuesr) {
    const auto fail = [](const char* why) {
        const std::string msg = std::string{"Internal: Unable to parse solver's response: "} + why;
        VL_WARN_MT(__FILE__, __LINE__, "randomize", msg.c_str());
        return false;
    };
    std::map<std::string, std::string> requested;  // Key -> term as asked
    std::istringstream tis{terms};
    for (std::string term; !(term = readSMTTerm(tis)).empty();) {
        std::string key;
        (void)phaseTermKey(term, key);  // Built from the registered variables, so always found
        requested.emplace(key, term);
    }
    std::map<std::string, std::string> staged;  // Term as asked -> value
    char c = 0;
    is >> c;  // The '(' opening the readSExpr-balanced reply
    while (true) {
        // The balanced reply breaks at its ')' first
        if (VL_UNCOVERABLE(!(is >> c))) return fail("invalid S-expression");
        if (c == ')') break;
        if (c != '(') return fail("invalid S-expression");
        std::string key;
        const VlRandomVar* const varp = phaseTermKey(readSMTTerm(is), key);
        const auto reqIt = requested.find(key);
        if (reqIt == requested.end()) return fail("unknown variable");  // So varp is set
        std::string value = readSMTLastTerm(is);
        // A scalar or element is a bit-vector; an array pinned whole is of its declared sort
        const bool wholeArray = key == varp->name() && varp->dimension();
        std::ostringstream sort;
        if (wholeArray) varp->emitType(sort);
        if (wholeArray ? !smtArrayOfSort(value, sort.str())
                       : !smtLiteralOfWidth(value, varp->width())) {
            return fail("invalid value");
        }
        if (!staged.emplace(reqIt->second, value).second) return fail("repeated variable");
    }
    if (staged.size() != requested.size()) return fail("incomplete model");
    for (const auto& entry : staged) solvedValuesr[entry.first] = entry.second;
    return true;
}

//======================================================================
// VlRandomizer

#ifdef VL_DEBUG
std::atomic<uint64_t> VlRandomizer::s_pendingAdded{0};
std::atomic<uint64_t> VlRandomizer::s_statesCreated{0};
std::atomic<uint64_t> VlRandomStringKeys::s_held{0};
std::atomic<uint64_t> VlRandomizerState::s_arrayElemsRecorded{0};
#endif

// Append to 'resultr' the sum of terms [lo, hi) of 'terms', which are 'termWidth' bits wide,
// as 'width' bits. Each half of the terms is summed apart, only as wide as its sum can reach,
// so the sum is exact, and the solver adds bit-vectors narrower than 'width' where it can.
static void sumTextOf(std::string& resultr, const VlQueue<std::string>& terms, int lo, int hi,
                      int termWidth, int width, const char* extendp) {
    // A sum of n terms, signed or not, fits in ceil(log2(n)) more bits than a term
    int ownWidth = termWidth;
    for (int reach = 1; reach < hi - lo && ownWidth < width; reach *= 2) ++ownWidth;
    if (ownWidth < width) {
        resultr += "((_ ";
        resultr += extendp;
        resultr += ' ';
        resultr += std::to_string(width - ownWidth);
        resultr += ") ";
    }
    if (hi - lo == 1) {
        resultr += terms.at(lo);
    } else {
        const int mid = lo + (hi - lo) / 2;
        resultr += "(bvadd ";
        sumTextOf(resultr, terms, lo, mid, termWidth, ownWidth, extendp);
        resultr += ' ';
        sumTextOf(resultr, terms, mid, hi, termWidth, ownWidth, extendp);
        resultr += ')';
    }
    if (ownWidth < width) resultr += ')';
}

std::string VlRandomizer::sumText(const VlQueue<std::string>& terms, int termWidth, int width,
                                  bool isSigned) {
    if (!terms.size()) return "(_ bv0 " + std::to_string(width) + ")";
    std::string result;
    sumTextOf(result, terms, 0, terms.size(), termWidth, width,
              isSigned ? "sign_extend" : "zero_extend");
    return result;
}

VlRandomizerState::VlRandomizerState() = default;
VlRandomizerState::~VlRandomizerState() = default;
VlRandomizerState::VlRandomizerState(const VlRandomizerState&) = default;

void VlRandomizer::createState() {
#ifdef VL_DEBUG
    ++s_statesCreated;
#endif
    m_statep.reset(new VlRandomizerState);
    for (const Pending& pending : m_pending) pending.m_makep(*m_statep, pending);
    std::vector<Pending>{}.swap(m_pending);
}

#ifdef VL_DEBUG
void VlRandomizerState::dump() const {
    for (const auto& var : m_vars) {
        VL_PRINTF("Variable (%d): %s\n", var.second->width(), var.second->name().c_str());
    }
    for (const std::string& c : m_constraints) VL_PRINTF("Constraint: %s\n", c.c_str());
}
#endif
