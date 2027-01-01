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
//*************************************************************************
///
/// \file
/// \brief Verilated randomization header
///
/// This file is included automatically by Verilator in some of the C++ files
/// it generates if randomization features are used.
///
/// This file is not part of the Verilated public-facing API.
/// It is only for internal use.
///
/// See the internals documentation docs/internals.rst for details.
///
//*************************************************************************
#ifndef VERILATOR_VERILATED_RANDOM_H_
#define VERILATOR_VERILATED_RANDOM_H_

#include "verilated.h"

#include <atomic>
#include <deque>
#include <functional>
#include <initializer_list>
#include <iomanip>
#include <iostream>
#include <memory>
#include <ostream>
#include <set>
#include <sstream>
#include <tuple>
#include <unordered_map>
#include <unordered_set>

//=============================================================================

// VlRandomExpr and subclasses represent expressions for the constraint solver.
class ArrayInfo final {
public:
    const std::string
        m_name;  // Name of the array variable, including index notation (e.g., arr[2][1])
    void* const m_datap;  // Reference to the array variable data
    const int m_index;  // Flattened (1D) index of the array element
    const std::vector<IData> m_indices;  // Multi-dimensional indices of the array element
    const std::vector<size_t> m_idxWidths;  // Multi-dimensional indices' bit widths

    ArrayInfo(const std::string& name, void* datap, int index, const std::vector<IData>& indices,
              const std::vector<size_t>& idxWidths)
        : m_name{name}
        , m_datap{datap}
        , m_index{index}
        , m_indices{indices}
        , m_idxWidths{idxWidths} {}
};
// Keyed by the array's base name and the element's ordinal, kept apart so that, e.g.,
// element 10 of 'a' and element 0 of 'a1' are distinct
using ArrayInfoMap = std::map<std::pair<std::string, int>, std::shared_ptr<const ArrayInfo>>;

class VlRandomVar VL_NOT_FINAL {
    std::string m_name;  // Variable name
    void* const m_datap;  // Reference to variable data
    const int m_width;  // Variable width in bits
    const int m_dimension;  //Variable dimension, default is 0
    const std::uint32_t m_randModeIdx;  // rand_mode index
    // Declared element by element, each a constant named by elementName(), as the compiler
    // found every constraint reads it only so (V3SolverSmt SolverScalarArrayVisitor)
    mutable bool m_scalar = false;
    mutable std::vector<std::string> m_elemNames;  // elementName() of each index, as built

public:
    VlRandomVar(const std::string& name, int width, void* datap, int dimension,
                std::uint32_t randModeIdx)
        : m_name{name}
        , m_datap{datap}
        , m_width{width}
        , m_dimension{dimension}
        , m_randModeIdx{randModeIdx} {}
    virtual ~VlRandomVar() = default;
    std::string name() const { return m_name; }
    int width() const { return m_width; }
    int dimension() const { return m_dimension; }
    virtual void* datap(int /*idx*/) const { return m_datap; }
    virtual bool isArray() const { return false; }  // Whether an array, of elements
    // A copy named 'name', with no rand_mode index, to merge into another randomizer
    virtual std::shared_ptr<const VlRandomVar> renamed(const std::string& name) const {
        return std::make_shared<const VlRandomVar>(name, m_width, m_datap, m_dimension,
                                                   std::numeric_limits<std::uint32_t>::max());
    }
    std::uint32_t randModeIdx() const { return m_randModeIdx; }
    bool scalar() const { return m_scalar; }
    void scalar(bool flag) const { m_scalar = flag; }
    // The constant declaring element 'index' of a scalar array, "<name>__Vs<8 hex digits>",
    // built once for each index up to the largest one an element of the array had
    const std::string& elementName(IData index) const {
        for (IData i = static_cast<IData>(m_elemNames.size()); i <= index; ++i) {
            m_elemNames.emplace_back();
            elementNameOf(m_elemNames.back(), m_name, i, "__Vs");
        }
        return m_elemNames[index];
    }
    // The constant declaring the element of a scalar array at 'indices', one per dimension:
    // of one dimension elementName(), else "<name>__Vs<8 hex digits of each>" joined by '_'
    std::string elementName(const std::vector<IData>& indices) const {
        if (indices.size() == 1) return elementName(indices[0]);
        std::string result;
        elementNameOf(result, m_name, indices, "__Vs");
        return result;
    }
    // Into resultr, "<name><tag><8 hex digits of index>"
    static void elementNameOf(std::string& resultr, const std::string& name, IData index,
                              const char* tag) {
        static const char* const s_digits = "0123456789abcdef";
        resultr = name + tag + "00000000";
        for (size_t i = resultr.size(); index; index >>= 4) resultr[--i] = s_digits[index & 0xf];
    }
    // Into resultr, "<name><tag>" and the 8 hex digits of each of indices, joined by '_'
    static void elementNameOf(std::string& resultr, const std::string& name,
                              const std::vector<IData>& indices, const char* tag) {
        static const char* const s_digits = "0123456789abcdef";
        resultr = name + tag;
        resultr.reserve(resultr.size() + indices.size() * 9);
        for (size_t level = 0; level < indices.size(); ++level) {
            if (level) resultr += '_';
            const size_t end = resultr.size() + 8;
            resultr.append(8, '0');
            for (IData index = indices[level], i = end; index; index >>= 4) {
                resultr[--i] = s_digits[index & 0xf];
            }
        }
    }
    bool randModeIdxNone() const { return randModeIdx() == std::numeric_limits<unsigned>::max(); }
    void set(const std::string& idx, const std::string& val) const;
    virtual void emitGetValue(std::ostream& s) const;
    virtual void emitExtract(std::ostream& s, int i) const;
    virtual void emitType(std::ostream& s) const;
    // Emit the expression referring to element j as a whole (the full var
    // for scalars, "(select arr idx...)" for array element j). Used by BSAT
    // to query/re-assert one whole element's value, not a single bit.
    virtual void emitElement(std::ostream& s, int j) const;
    // The text emitElement() emits of element j of an array, built once, then again only
    // where the element is registered again or declared otherwise
    virtual const std::string& elementTerm(int j) const;
    // Emit the current runtime value of element j (see emitElement) as an SMT literal
    void emitConcreteValue(std::ostream& s, int j) const;
    virtual int totalWidth() const;
    // Number of elements; none for a variable of no width, as a class handle a constraint
    // reads, which the solver rejects
    int elementCount() const { return m_width ? totalWidth() / m_width : 0; }
    mutable std::shared_ptr<const ArrayInfoMap> m_arrVarsRefp;
    void setArrayInfo(const std::shared_ptr<const ArrayInfoMap>& arrVarsRefp) const {
        m_arrVarsRefp = arrVarsRefp;
        // Counts depend on the array info, which may come from another randomizer
        // sharing this variable
        count_cache.clear();
    }
    mutable std::map<std::string, int> count_cache;
    // Count the elements again, as registered again, see countMatchingElements
    void clearCounts() const { count_cache.clear(); }
    // Drop the element texts elementTerm() built, as the elements are registered again
    virtual void clearTerms() const {}
    int countMatchingElements(const ArrayInfoMap& arr_vars, const std::string& base_name) const {
        if (VL_LIKELY(count_cache.find(base_name) != count_cache.end()))
            return count_cache[base_name];
        int count = 0;
        for (int index = 0; arr_vars.find({base_name, index}) != arr_vars.end(); ++index) {
            ++count;
        }
        count_cache[base_name] = count;
        return count;
    }
    bool hasMatchingElements(const ArrayInfoMap& arr_vars, const std::string& base_name) const {
        return arr_vars.find({base_name, 0}) != arr_vars.end();
    }
};
// SMT key width per associative-array level (string = 64, its ordinal; integral = 8 * sizeof).
template <typename T>
struct VlRandomAssocKeyWidths final {
    static void push(std::vector<size_t>&) {}
};
template <typename T_Key, typename T_Value, typename T_KeyLess>
struct VlRandomAssocKeyWidths<VlAssocArray<T_Key, T_Value, T_KeyLess>> final {
    static void push(std::vector<size_t>& widths) {
        widths.push_back(std::is_same<T_Key, std::string>::value ? 64 : sizeof(T_Key) * 8);
        VlRandomAssocKeyWidths<T_Value>::push(widths);
    }
};
template <typename T>
class VlRandomArrayVarTemplate final : public VlRandomVar {
    // Static key widths per level for the empty-array declaration fallback
    const std::vector<size_t> m_fallbackIdxWidths;

public:
    VlRandomArrayVarTemplate(const std::string& name, int width, void* datap, int dimension,
                             std::uint32_t randModeIdx, const std::vector<size_t>& idxWidths = {})
        : VlRandomVar{name, width, datap, dimension, randModeIdx}
        , m_fallbackIdxWidths{idxWidths} {}
    bool isArray() const override { return true; }
    std::shared_ptr<const VlRandomVar> renamed(const std::string& name) const override {
        const auto copyp = std::make_shared<const VlRandomArrayVarTemplate>(
            name, width(), VlRandomVar::datap(0), dimension(),
            std::numeric_limits<std::uint32_t>::max(), m_fallbackIdxWidths);
        copyp->scalar(scalar());
        return copyp;
    }
    void* datap(int idx) const override {
        const auto it = m_arrVarsRefp->find({name(), idx});
        if (VL_LIKELY(it != m_arrVarsRefp->end())) return it->second->m_datap;
        VL_FATAL_MT(__FILE__, __LINE__, "randomize", "indexed_name not found in m_arr_vars");
        return nullptr;  // LCOV_EXCL_BR_LINE
    }
    void emitHexs(std::ostream& s, const std::vector<IData>& indices, const size_t bit_width,
                  size_t idx) const {
        for (int j = bit_width - 4; j >= 0; j -= 4) {
            s << "0123456789abcdef"[(indices[idx] >> j) & 0xf];
        }
    }
    void emitSelect(std::ostream& s, const std::vector<IData>& indices,
                    const std::vector<size_t>& idxWidths) const {
        if (scalar()) {
            s << elementName(indices);
            return;
        }
        const size_t num_indices = idxWidths.size();
        size_t wide_size = 0;

        for (size_t idx = 0; idx < num_indices; ++idx) s << "(select ";
        s << name();

        for (size_t idx = 0; idx < num_indices; ++idx) {
            const size_t bit_width = idxWidths[idx];
            s << " #x";

            const size_t emit_count = (bit_width > 32) ? (idxWidths[idx] / 32) : 1;

            for (size_t i = 0; i < emit_count; ++i) {
                emitHexs(s, indices, (bit_width > 32) ? 32 : bit_width, wide_size + i);
            }

            wide_size += (idxWidths[idx] > 32) ? (idxWidths[idx] / 32) : 1;
            s << ")";
        }
    }
    void emitGetValue(std::ostream& s) const override {
        const int elementCounts = countMatchingElements(*m_arrVarsRefp, name());
        for (int i = 0; i < elementCounts; ++i) {
            const auto it = m_arrVarsRefp->find({name(), i});
            if (it != m_arrVarsRefp->end()) {
                const std::vector<IData>& indices = it->second->m_indices;
                const std::vector<size_t>& idxWidths = it->second->m_idxWidths;
                if (scalar()) s << ' ';
                emitSelect(s, indices, idxWidths);
            } else {
                VL_FATAL_MT(__FILE__, __LINE__, "randomize",
                            "indexed_name not found in m_arr_vars");
            }
        }
    }
    void emitType(std::ostream& s) const override {
        const auto it = m_arrVarsRefp->find({name(), 0});
        if (it != m_arrVarsRefp->end()) {
            const std::vector<size_t>& idxWidths = it->second->m_idxWidths;
            if (dimension() > 0) {
                for (int i = 0; i < dimension(); ++i) {
                    s << "(Array (_ BitVec " << idxWidths[i] << ") ";
                }
                s << "(_ BitVec " << width() << ")";
                for (int i = 0; i < dimension(); ++i) s << ")";
            }
        } else {
            if (dimension() > 0) {
                // Empty array: declare from the static key widths, not a 32-bit default.
                for (int i = 0; i < dimension(); ++i) {
                    const size_t idxWidth = i < static_cast<int>(m_fallbackIdxWidths.size())
                                                ? m_fallbackIdxWidths[i]
                                                : 32;
                    s << "(Array (_ BitVec " << idxWidth << ") ";
                }
                s << "(_ BitVec " << width() << ")";
                for (int i = 0; i < dimension(); ++i) s << ")";
            } else {
                VL_FATAL_MT(__FILE__, __LINE__, "randomize",
                            "indexed_name not found in m_arr_vars");
            }
        }
    }
    int totalWidth() const override {
        const int elementCounts = countMatchingElements(*m_arrVarsRefp, name());
        return width() * elementCounts;
    }
    // Of each element as elementTerm() built its text: the registration it was of, held so
    // that no other is at its address, whether declared element by element, and the text
    struct ElemTerm final {
        std::shared_ptr<const ArrayInfo> infop;
        bool scalar = false;
        std::string term;
    };
    mutable std::vector<ElemTerm> m_elemTerms;
    void clearTerms() const override { m_elemTerms.clear(); }
    const std::string& elementTerm(int j) const override {
        const auto it = m_arrVarsRefp->find({name(), j});
        // drawUnique, the only caller, gives a j below the count of this map's keys {name(), 0},
        // {name(), 1}, ... (countMatchingElements), so each is found
        if (VL_UNCOVERABLE(it == m_arrVarsRefp->end())) {
            // LCOV_EXCL_START
            VL_FATAL_MT(__FILE__, __LINE__, "randomize", "indexed_name not found in m_arr_vars");
            // LCOV_EXCL_STOP
        }
        if (m_elemTerms.size() <= static_cast<size_t>(j)) m_elemTerms.resize(j + 1);
        ElemTerm& elemTerm = m_elemTerms[j];
        if (elemTerm.infop != it->second || elemTerm.scalar != scalar()) {
            std::ostringstream os;
            emitElement(os, j);
            elemTerm = ElemTerm{it->second, scalar(), os.str()};
        }
        return elemTerm.term;
    }
    void emitElement(std::ostream& s, int j) const override {
        const auto it = m_arrVarsRefp->find({name(), j});
        // Callers take j from totalWidth(), which counts these same keys, so the element
        // should always be there
        if (VL_UNCOVERABLE(it == m_arrVarsRefp->end())) {
            // LCOV_EXCL_START
            VL_FATAL_MT(__FILE__, __LINE__, "randomize", "indexed_name not found in m_arr_vars");
            return;
            // LCOV_EXCL_STOP
        }
        s << ' ';
        emitSelect(s, it->second->m_indices, it->second->m_idxWidths);
    }  // LCOV_EXCL_BR_LINE
    void emitExtract(std::ostream& s, int i) const override {
        const int j = i / width();
        i = i % width();
        s << " ((_ extract " << i << ' ' << i << ')';
        if (scalar()) s << ' ';
        const auto it = m_arrVarsRefp->find({name(), j});
        if (it != m_arrVarsRefp->end()) {
            const std::vector<IData>& indices = it->second->m_indices;
            const std::vector<size_t>& idxWidths = it->second->m_idxWidths;
            emitSelect(s, indices, idxWidths);
        } else {
            VL_FATAL_MT(__FILE__, __LINE__, "randomize", "indexed_name not found in m_arr_vars");
        }
        s << ')';
    }
};

class VlSolverSession;

//=============================================================================
// The randomize() calls in progress on this thread. An object keeps, per phase, the stamp of
// the outermost call that randomized it, or called its callbacks, so a call reaches it once,
// however many rand handles lead to it.
//
// A call is either a member call, made by an object holding the object (the holder calls
// memberCall() first, and the called method takes the flag with takeMemberCall()), or a user
// call: the outermost call, or one by a callback or other user code during a call. Every call
// begins with enter() or enterMember() and ends with exit():
//  * A user call takes a fresh stamp(); a member call keeps the stamp() of the call it is in.
//    exit() restores the stamp() of the call it returns to. So the guards of an object comparing
//    stamp() run its callbacks and randomization once per user call, whichever handle or route
//    reaches it, and again for a user call by a callback.
//  * An object whose randomization is in progress, from its pre-randomize phase to its
//    post-randomize phase, is marked with the stamp() of its call; a member call of a call by a
//    callback reaching it again while that call is in progress joins it (joins()): skips its
//    callbacks and its own solve, which the call in progress runs; a call that merged the object
//    into its own solve may still choose its values. A call by user code, as the object's own
//    pre_randomize() calling its randomize(), does not join, and leaves the object's once-per-call
//    stamps of the calls it is in as they were (keep()). An object whose post-randomize phase
//    did not run in the call that marked it, as when a holder's pre_randomize() nulls its handle,
//    stays marked until that call returns. This is implementation-defined (IEEE 1800-2023 18.6
//    does not define it). Randomizing one object by two threads at once is not supported.
//  * A solve of the objects several rand class handles of an object reach, in one solve
//    (jointBegin()), randomizes and merges each once, by its own frame, and puts back the
//    stamps it took (jointTake()) if it fails, so a failed call leaves them to be randomized
//    again; the frame ends before the call does, so those are put back before the stamps a
//    call by user code kept (keep()).
//  * Whether a call is a member call is passed from the called method's own taken flag
//    (enterMember()), never kept between methods.
class VlRandomizeCall final {
    static std::atomic<uint64_t> s_calls;  // Calls begun, on any thread

public:
    // Who makes the next call
    enum class Origin : uint8_t {
        USER,  // User code
        MEMBER,  // An object holding the object
        MEMBER_WALK  // The walk of an object holding the object, whose phases also reach it
    };

private:
    // This thread's state read on each call, together so it is reached once
    struct State final {
        // Stamp of this thread's innermost call not made by an object holding the object,
        // unique over threads, so another thread's call does not take an object as randomized
        uint64_t m_stamp = 0;
        // Stamp of this thread's outermost call in progress: the stamps of the calls in
        // progress are from it to m_stamp, as stamps increase
        uint64_t m_outer = 0;
        size_t m_keptCount = 0;  // s_kept.size(), read without the vector
        uint64_t m_joinSteps = 0;  // See joinSteps()
        uint32_t m_depth = 0;  // Calls in progress
        Origin m_origin = Origin::USER;  // Who makes the next call, taken by it
    };
    static thread_local State s_st;
    // The stamps of the calls the calls in progress are in; per thread, as the calls of each
    // thread nest independently
    static thread_local std::vector<uint64_t> s_stamps;
    // A stamp of an object's once-per-call phase or part, set by a call made by user code while
    // a call it is in had set it, put back when the inner call returns, so that the outer call
    // does not run the phase or part again for another handle reaching the object
    struct Kept final {
        uint64_t* m_stampp;  // The stamp field
        uint64_t m_stamp;  // Its value before
        VlClassRef<VlClass> m_objp;  // Keeps the object of the field alive
        // Stamp of the call by user code that set it: put back when that call returns, not
        // when a call by an object holding the object within it does
        uint64_t m_by;
    };
    static thread_local std::vector<Kept> s_kept;
    static void restoreKept() VL_MT_SAFE;
    // The objects a walk of rand class handles reached, see reach()
    static thread_local std::unordered_set<const void*>* s_reachedp;
    static thread_local bool s_reachedTwice;  // The walk reached an object twice
    // A solve of the objects reached by an object's rand class handles in one solve, see
    // jointBegin()
    struct JointFrame final {
        std::unordered_set<const void*> visited;  // The objects walked, see jointVisit()
        // The objects and parts of their basic randomization run, see basicOnce(): the address
        // of an object with the part in its low bits, which an object's alignment leaves clear
        std::unordered_set<uintptr_t> basics;
        // The stamps taken, and their values before, see jointTake()
        std::vector<std::pair<uint64_t*, uint64_t>> stamps;
    };
    // The solves in progress, innermost last, as one may run in the basic randomization of
    // the objects of another's (that of the objects of an array of rand class handles)
    static std::vector<JointFrame>& jointFrames() VL_MT_SAFE;
    [[noreturn]] static void badMemberCall() VL_MT_SAFE;
    [[noreturn]] static void badExit() VL_MT_SAFE;

    // A call by an object holding the object keeps the stamp of the call it is in
    static void enterCall(bool member) VL_MT_SAFE {
        State& st = s_st;
        // An origin left set means a call was skipped after the origin was set, or reached a
        // method not taking it: it is cleared below, so the call is one by user code, as the
        // method takes it; a debug build (VL_DEBUG) stops instead
#ifdef VL_DEBUG
        if (VL_UNLIKELY(st.m_origin != Origin::USER)) badMemberCall();
#endif
        s_stamps.push_back(st.m_stamp);
        if (!st.m_depth++) {
            st.m_stamp = s_calls.fetch_add(1, std::memory_order_relaxed) + 1;
            st.m_outer = st.m_stamp;
        } else if (!member) {
            st.m_stamp = s_calls.fetch_add(1, std::memory_order_relaxed) + 1;
        }
        st.m_origin = Origin::USER;
    }

public:
    // Taken before, so an origin left by a call not taking it does not apply
    static void enter() VL_MT_SAFE { enterCall(false); }
    // A call by an object holding the object, taking the origin
    static void enterMember() VL_MT_SAFE { enterCall(true); }
    static void exit() VL_MT_SAFE {
        if (VL_UNLIKELY(s_stamps.empty())) {  // Pairs with an enter()
#ifdef VL_DEBUG
            badExit();
#endif
            return;
        }
        State& st = s_st;
        --st.m_depth;
        const uint64_t exited = st.m_stamp;
        st.m_stamp = s_stamps.back();
        s_stamps.pop_back();
        // Only calls by user code keep stamps (Kept::m_by), so only their returns put them back
        if (VL_UNLIKELY(st.m_keptCount) && st.m_stamp != exited) restoreKept();
    }
    static uint64_t stamp() VL_MT_SAFE { return s_st.m_stamp; }
    // Whether a call reaching an object marked with the stamp of a call joins its randomization
    // in progress: marked by another call this call is in, still in progress (see V3Randomize's
    // OnceGuard); a mark of a call no longer in progress does not join. The stamps of the calls
    // in progress on this thread, calls by objects holding the objects included, never decrease
    // from the outermost one, so they are searched by halves, as stamps of calls no longer in
    // progress may be within their range
    static bool joins(uint64_t mark) VL_MT_SAFE {
        // Not of a call in progress: before the outermost one, or this one or later
        State& st = s_st;
        if (VL_LIKELY(mark < st.m_outer || mark >= st.m_stamp)) return false;
        size_t lo = 0;
        size_t hi = s_stamps.size();
        while (lo < hi) {
            ++st.m_joinSteps;
            const size_t mid = lo + (hi - lo) / 2;
            if (s_stamps[mid] < mark) {
                lo = mid + 1;
            } else {
                hi = mid;
            }
        }
        return lo < s_stamps.size() && s_stamps[lo] == mark;
    }
    // Steps of the searches of joins() on this thread, for tests of their cost
    static uint64_t joinSteps() VL_MT_SAFE { return s_st.m_joinSteps; }
    // Before a once-per-call stamp of objp is set, when joins(stamp), so it is the stamp of a
    // call this call is in: put it back when this call returns (see Kept)
    template <typename T_Class>
    static void keep(uint64_t& stamp, const VlClassRef<T_Class>& objp) VL_MT_SAFE {
        s_kept.push_back({&stamp, stamp, objp, s_st.m_stamp});
        ++s_st.m_keptCount;
    }
    // The guards of the randomization of an object, each one call so that every class
    // randomized has little code for them. Set a once-per-call stamp of objp to the stamp of
    // the call, keeping it if it is that of a call this call is in (see keep)
    template <typename T_Class>
    static void setStamp(uint64_t& stamp, T_Class* objp) VL_MT_SAFE {
        if (VL_UNLIKELY(joins(stamp))) keep(stamp, VlClassRef<T_Class>{objp});
        stamp = s_st.m_stamp;
    }
    template <typename T_Class>
    static void setStamp(uint64_t& stamp, const VlClassRef<T_Class>& objp) VL_MT_SAFE {
        if (VL_UNLIKELY(joins(stamp))) keep(stamp, objp);
        stamp = s_st.m_stamp;
    }
    // Whether a once-per-call stamp of objp is not that of the call: then set it (setStamp)
    template <typename T_Obj>
    static bool takeStamp(uint64_t& stamp, const T_Obj& objp) VL_MT_SAFE {
        if (stamp == s_st.m_stamp) return false;
        setStamp(stamp, objp);
        return true;
    }
    // Whether a guarded method of an object runs: not if called by an object holding the object
    // (member) and the object's stamp of the method is that of this call, or the call marking
    // it (mark) is one this call is in, which it joins (see joins)
    static bool runs(bool member, uint64_t stamp, uint64_t mark) VL_MT_SAFE {
        if (member && joins(mark)) return false;
        return !member || stamp != s_st.m_stamp;
    }
    // runs() for the pre-randomize phase, which also marks an object it does not join with the
    // stamp of the call, unless a call this call is in still marks it
    static bool runsPre(bool member, uint64_t stamp, uint64_t& mark) VL_MT_SAFE {
        if (member && joins(mark)) return false;
        if (!joins(mark)) mark = s_st.m_stamp;
        return !member || stamp != s_st.m_stamp;
    }
    // Clear the mark of runsPre() as the call that set it ends the randomization
    static void unmarkInCall(uint64_t& mark) VL_MT_SAFE {
        if (mark == s_st.m_stamp) mark = 0;
    }
    static void memberCall() VL_MT_SAFE {
        Origin& origin = s_st.m_origin;
        if (origin == Origin::USER) origin = Origin::MEMBER;
    }
    static void walkCall() VL_MT_SAFE { s_st.m_origin = Origin::MEMBER_WALK; }
    static Origin takeOrigin() VL_MT_SAFE {
        State& st = s_st;
        const Origin taken = st.m_origin;
        st.m_origin = Origin::USER;
        return taken;
    }
    static bool takeMemberCall() VL_MT_SAFE { return takeOrigin() != Origin::USER; }
    // A walk of the objects of rand class handles, from an object randomizing them each by its
    // own randomize(), finding whether one is reached along two handles, so is solved once
    // with the others (IEEE 1800-2023 18.4)
    static void reachBegin() VL_MT_SAFE;
    // Whether objp is reached first, so its handles are walked
    static bool reach(const void* objp) VL_MT_SAFE {
        if (s_reachedp->insert(objp).second) return true;
        s_reachedTwice = true;
        return false;
    }
    // Whether the walk reached an object twice
    static bool reachEnd() VL_MT_SAFE;
    // A solve, then, of the objects such handles reach in one solve, each object walked,
    // randomized and merged once: begin it, and end it, restoring the stamps taken unless ok
    static void jointBegin() VL_MT_SAFE { jointFrames().emplace_back(); }
    static void jointEnd(bool ok) VL_MT_SAFE;
    // Whether objp is walked first in the solve
    static bool jointVisit(const void* objp) VL_MT_SAFE {
        return jointFrames().back().visited.insert(objp).second;
    }
    // Whether the object of the stamp of randomization stampr is randomized in the solve, not
    // in the call already: then it takes the stamp of the call
    static bool jointTake(uint64_t& stampr) VL_MT_SAFE {
        if (stampr == s_st.m_stamp) return false;
        jointMark(stampr);
        return true;
    }
    // Give stampr, of an object solved in the solve, the stamp of the call
    static void jointMark(uint64_t& stampr) VL_MT_SAFE {
        jointFrames().back().stamps.emplace_back(&stampr, stampr);
        stampr = s_st.m_stamp;
    }
    // Whether part 'part' of the basic randomization of objp runs: once in such a solve, else
    // always
    static bool basicOnce(const void* objp, int part) VL_MT_SAFE {
        std::vector<JointFrame>& frames = jointFrames();
        return frames.empty()
               || frames.back().basics.insert(reinterpret_cast<uintptr_t>(objp) | part).second;
    }
};
// Compiled code compares a taken origin with its value
static_assert(static_cast<int>(VlRandomizeCall::Origin::MEMBER_WALK) == 2,
              "Origin values are fixed");
enum class VlSolverStatus : uint8_t;

// String keys of associative arrays, numbered for the solver as their characters, however many,
// are no fixed-width index: each key's ordinal, and the generation (see newGeneration) that last
// met it. Holds the keys the last randomize() met, not every key ever met.
class VlRandomStringKeys final {
    std::unordered_map<std::string, std::pair<QData, uint64_t>> m_keys;
    QData m_next = 0;  // Ordinal of the next key met, as none is reused
    uint64_t m_generation = 0;  // Generation of the randomize() under way
#ifdef VL_DEBUG
    static std::atomic<uint64_t> s_held;  // Keys all randomizers hold
#endif

public:
#ifdef VL_DEBUG
    VlRandomStringKeys() = default;
    VlRandomStringKeys(const VlRandomStringKeys& other)
        : m_keys{other.m_keys}
        , m_next{other.m_next}
        , m_generation{other.m_generation} {
        s_held += m_keys.size();
    }
    VlRandomStringKeys& operator=(const VlRandomStringKeys& other) {
        s_held -= m_keys.size();
        m_keys = other.m_keys;
        m_next = other.m_next;
        m_generation = other.m_generation;
        s_held += m_keys.size();
        return *this;
    }
    ~VlRandomStringKeys() { s_held -= m_keys.size(); }
    // Keys all randomizers hold, for tests to bound
    static uint64_t held() { return s_held; }
#endif
    // Ordinal naming 'key' to the solver, numbered as first met, never sharing a number
    QData ordinal(const std::string& key) {
        const auto it = m_keys.find(key);
        if (it != m_keys.end()) {
            it->second.second = m_generation;
            return it->second.first;
        }
#ifdef VL_DEBUG
        ++s_held;
#endif
        m_keys.emplace(key, std::make_pair(m_next, m_generation));
        return m_next++;
    }
    // Start a randomize(): forget the keys the one before did not meet. Their ordinals are not
    // reused, so no name made from a forgotten key's ordinal names another key.
    void newGeneration() {
        for (auto it = m_keys.begin(); it != m_keys.end();) {
            if (it->second.second < m_generation) {
                it = m_keys.erase(it);
#ifdef VL_DEBUG
                --s_held;
#endif
            } else {
                ++it;
            }
        }
        ++m_generation;
    }
};

//=============================================================================
// Object holding constraints and variable references.
class VlRandomizerState VL_NOT_FINAL {
    // MEMBERS
    std::vector<std::string> m_constraints;  // Solver-dependent hard constraints
    std::vector<std::string> m_freshVars;  // Solver constants of fresh_const()
    // Of each random scalar a hard constraint holds below a bound, by its storage, the fewest
    // bits the bounds leave it, see upper_bound()
    std::unordered_map<const void*, int> m_upperBits;
    // A read through a non-rand class handle, see candidate()
    struct Candidate final {
        std::string name;  // Solver name of the read
        const void* datap;  // Storage read
        int width;  // Bits read
        std::string value;  // Value read when its constraints were set up
        size_t constraint;  // The hard constraint reading it, if the next one set up is
        // Of a read by its object, as resolveObjectReads() resolves it
        const void* objp = nullptr;  // The object read
        bool active = false;  // Whether the member's rand_mode is on
        const char* domain = nullptr;  // The values of its enum, if it has one
        const char* readName = nullptr;  // The name of the read, for its warning
        bool randc = false;  // Whether the member is randc
        const char* filename = nullptr;  // Where it is read
        uint32_t linenum = 0;  // Where it is read
    };
    std::vector<Candidate> m_candidates;  // Since clearConstraints()
    size_t m_resolvedCandidates = 0;  // Of m_candidates, those resolveObjectReads() resolved
    // The objects of the random set of this randomize(), each merged into its solve or the
    // object randomized (see random_object), the objects of rand class handles randomized by
    // their own randomize() (see own_object), and the variables resolveObjectReads() registered
    // for members of objects of the set no other registration has; since clearConstraints()
    std::unordered_set<const void*> m_randomObjps;
    std::unordered_set<const void*> m_ownObjps;
    std::vector<std::string> m_objectReadVars;
    // Constants of indices a constraint selects from a scalar array that has no element there,
    // by name, with their widths: declared, so a guard of the select keeps its meaning (an
    // array whose size is solved has the elements of its size only after the size phase), but
    // never read back
    struct GhostElem final {
        int m_width;  // Width of the array's elements
        std::string m_array;  // Name of the array
        IData m_index;  // Index of the element
    };
    std::map<std::string, GhostElem> m_ghostElems;
    // Terms of elements of multi-dimensional scalar arrays, as elemTermAt returns them
    std::unordered_set<std::string> m_elemTerms;
    // Terms of elements a constraint selects from a scalar array at an index the solver gives
    // (q[$] of a queue whose size is solved, or with a random offset), in order: each defined,
    // see emitDeclares, as the element terms of its index, the earlier ones' if at theirs, or
    // a constant of its own
    struct ChainElem final {
        std::string m_name;  // Its constant
        std::string m_array;  // Name of the array
        std::string m_index;  // SMT term of its index, in the 32-bit index sort
    };
    std::vector<ChainElem> m_chainElems;
    // Each scalar array element's constant, by name, as last declared, see emitDeclares
    mutable std::unordered_map<std::string,
                               std::pair<const VlRandomVar*, std::shared_ptr<const ArrayInfo>>>
        m_scalarElems;
    // Solver variables the hard constraints name, flattened in m_constraints order; the
    // string literals of the generated code, so stored without copying
    std::vector<const char*> m_constraintVarNames;
    // Per hard constraint, the end of its names in m_constraintVarNames
    std::vector<size_t> m_constraintVarEnds;
    std::vector<std::string>
        m_constraints_line;  // fileline content of the constraint for unsat constraints
    std::vector<uint32_t> m_constraintsColumn;  // Per m_constraints_line, its item's column
    std::vector<std::string> m_softConstraints;  // Soft constraints, lowest priority first
    std::vector<uint32_t> m_softIds;  // Per soft constraint, its number in this setup
    // Where a soft constraint or dist pick is, for warnings
    struct SoftSite final {
        const char* filename = "";  // Of its constraint
        uint32_t linenum = 0;  // Of its constraint
        uint32_t column = 0;  // Of its item
        bool pick = false;  // A dist pick
    };
    std::vector<SoftSite> m_softSites;  // By number of a soft constraint or dist pick
    // Solver variables the soft constraints are disabled by, flattened in m_softConstraints
    // order; copied, as the name of an object in an array is formatted at runtime
    std::vector<std::string> m_softVarNames;
    // Per soft constraint, the end of its names in m_softVarNames
    std::vector<size_t> m_softVarEnds;
    // The picks of dists (soft_dist), lowest priority first, all of a lower priority than
    // m_softConstraints, and their names likewise
    std::vector<std::string> m_distPicks;
    std::vector<uint32_t> m_distPickIds;  // Like m_softIds
    uint32_t m_softIdNext = 0;  // Number of the next soft constraint or dist pick
    std::vector<std::string> m_distPickVarNames;
    std::vector<size_t> m_distPickVarEnds;
    uint64_t m_softNamings = 0;  // Relaxations that named their softs (relaxSoftConstraints)
    // Per number of a soft constraint (m_softIds), whether the last relaxation kept it
    std::vector<bool> m_softKept;
    bool m_softUndecided = false;  // The last relaxation could not decide a soft constraint
    // A later phase of a solve before asserts the softs the first phase kept, see solvePhases
    bool m_relaxKeep = false;
    int m_relaxBaseDepth = 0;  // The level the last relaxation started at, see there
    bool m_relaxSlowHard = false;  // The last relaxation found the hard constraints slow
    uint64_t m_relaxRaised = 0;  // The limit this call sized from slow hard constraints, if any
    uint64_t m_relaxCarried = 0;  // m_relaxRaised of a solve before, of the same constraints
    bool m_freshBuild = false;  // A build not over the persistent base (see level0Rebuilt)
    // Build the session again from a (reset), not over a persistent base, so it has no scope
    void level0Rebuilt(VlSolverSession& sess, const std::function<void()>& rebuild);
    // The soft constraints held, so taken as hard ones (see hold_softs): of the call in
    // progress, not of the constraints, so a copy of a state starts with none, and a state is
    // not assigned (see VlRandomizer::operator=)
    struct SoftHold final {
        // Per number of a soft constraint, its position in the setup, whether it is held, as the
        // same setup made again registers the same constraints in the same order
        std::vector<bool> held;
        uint32_t count = 0;  // Of the setup held, the soft constraints and dist picks
        const void* sourcep = nullptr;  // The randomizer this state's is a copy of, if any
        bool on = false;  // Whether they are held
        SoftHold() = default;
        SoftHold(const SoftHold&) {}
        SoftHold& operator=(const SoftHold&) = delete;
    };
    SoftHold m_softHold;
    // A dist whose value is drawn by weight against the solver (see solveDist), as dist_add()
    // and dist_bucket() registered it. Its numbers are words, least significant first.
    using DistWords = std::vector<EData>;
    struct DistPiece final {
        DistWords first;  // First value, of the dist expression's width
        DistWords count;  // Number of consecutive values, wrapping at that width
    };
    struct DistBucket final {
        DistWords mass;  // Weight, times the number of values for ':=' on a range
        std::vector<DistPiece> pieces;  // Its values, nonempty
    };
    struct DistSite final {
        std::string target;  // Solver term of the dist expression
        // Name m_distValues keeps the value drawn under, if not target: of a merged one (see
        // merge_nested) of a variable alone, its name here
        std::string valueName;
        int width = 0;  // Of the dist expression
        bool soft = false;  // Of a soft constraint, drawn while relaxation keeps that
        bool rangeMass = false;  // Items weigh as a whole (IEEE 1800-2023), else each value
        uint32_t softId = 0;  // Of its soft constraint, see m_softIds
        const char* filename = "";  // Of the constraint, for messages
        uint32_t linenum = 0;  // Of the constraint, for messages
        uint32_t column = 0;  // Of the dist, telling two of a line apart in warnings
        std::vector<DistBucket> buckets;  // Of nonzero mass, in item order
        std::vector<std::string> varNames;  // The variables its term names, see distVarNames
        bool varNamesFound = false;  // varNames found, see preferredGroups
    };
    std::vector<DistSite> m_dists;  // In setup order
    // The words of a value, see dist_bucket()
    template <typename T>
    static void distWords(const T& value, DistWords& wordsr) {
        const uint64_t bits = value;
        wordsr = {static_cast<EData>(bits), static_cast<EData>(bits >> VL_EDATASIZE)};
    }
    template <std::size_t N_Words>
    static void distWords(const VlWide<N_Words>& value, DistWords& wordsr) {
        wordsr.assign(value.data(), value.data() + N_Words);
    }
    // Add a piece of count values from first, unless it has none
    template <typename T_First, typename T_Count>
    static void distAddPiece(DistBucket& bucketr, const T_First& first, const T_Count& count) {
        DistPiece piece;
        distWords(count, piece.count);
        if (!VL_MOSTSETBITP1_W(piece.count.size(), WDataInP::external(piece.count.data()))) {
            return;
        }
        distWords(first, piece.first);
        bucketr.pieces.push_back(std::move(piece));
    }
    std::map<std::string, std::shared_ptr<const VlRandomVar>> m_vars;  // Solver-dependent
    // A 'randomize() with' call through a handle of a class that classes sizing arrays extend,
    // which the object's own randomize() solves, its constraint setups running the call's setup
    // (see inline_begin). Per thread and call, so an object holds nothing for it.
    struct InlineCall final {
        const VlRandomizerState* ownerp;  // State of the object randomized
        IData site;  // The call's site, whose setup the setups of the object's class run
        std::vector<const void*> captures;  // The values the call captures, see inline_load
        std::set<std::string> names;  // Variables its constraints name, or only it registers
        // Their solution: name, index and value, see release_inline
        std::vector<std::tuple<std::string, std::string, std::string>> kept;
        std::set<std::string> added;  // Variables only the call's setup registers
        // Registrations before the call's setup, held so that a new one cannot take the address
        // of one the setup replaced
        std::unordered_set<std::shared_ptr<const VlRandomVar>> before;
        size_t hardNames;  // Size of m_constraintVarNames before the call's setup
        uint32_t solves;  // Solves that succeeded in the call
        bool resized;  // The sizes are solved and resized, see inline_resize
    };
    static thread_local std::vector<InlineCall> s_inlineCalls;  // In progress, innermost last
    // Scratch buffer for randomConstraint(), reused across calls
    std::vector<const VlRandomVar*> m_randomConstraintVars;
    std::set<std::string> m_disabledVars;  // Variables with rand_mode off (skip write-back)
    // Members, by name, of structs with no rand or randc member, registered as a constraint
    // names them in their struct type, with their ids; see findUnnamedMembers
    std::map<std::string, std::uint32_t> m_nonRandMembers;
    // Ids of the members the constraints of this randomizer name (see name_member)
    std::unordered_set<std::uint32_t> m_namedMemberIds;
    // Of m_nonRandMembers, those no constraint of the solve names, so state in it
    std::set<std::string> m_unnamedMembers;
    // variables
    // Names and bytes of variables
    using KeptValues = std::vector<std::pair<std::string, std::string>>;
    KeptValues m_solution;  // The solved values, see keep_solution
    std::vector<std::function<void()>> m_solutionNative;  // Those of native arrays, sampled
    KeptValues m_prior;  // The values before the solve, see keep_prior
    std::map<std::string, std::set<std::string>> m_priorRandc;  // m_randcUsedValues then
    KeptValues m_roundValues;  // The values before a function-call solve round first set them
    std::unordered_set<std::string> m_roundKept;  // Variables in m_roundValues
    // Array size variables, by registered name, which a solve of array sizes alone sets
    std::unordered_set<std::string> m_sizeVars;
    // Of each variable, the bits no constraint reads, (lsb, width), see freeBits()
    std::map<std::string, std::vector<std::pair<int, int>>> m_freeBits;
    std::unordered_set<std::string> m_heldLookups;  // See markHeldLookup
    // Size assignments the size solves of this call exclude (see exclude_sizes)
    std::vector<std::string> m_sizeExclusions;
    bool m_quietUnsat = false;  // An unsatisfied solve is not reported (see quiet_unsat)
    bool m_unsat = false;  // The last solve failed as its constraints are unsatisfied
    ArrayInfoMap m_arr_vars;  // Tracks each element in array structures for iteration
    // Arrays whose elements must be distinct grouped by unique constraint
    std::map<uint32_t, std::unordered_set<std::string>> m_uniqueArrays;
    struct KeySet final {  // An associative array read, see key_set()
        int keyWidth;
        int valueWidth;
        // Records the array's current elements into a randomizer state, this one or a copy, as
        // for a randomize() with clause or an object copied with 'new'
        std::function<void(VlRandomizerState&)> record;
    };
    std::map<std::string, KeySet> m_keySets;  // By array, ordered for a deterministic solver text
    // Associative arrays of integral elements, named in the constraints also when their
    // rand_mode() is off, as then pinned (see emitDeclares)
    std::unordered_set<std::string> m_pinnedArrays;
    // The component of each variable a constraint names, see buildComponents()
    std::unordered_map<std::string, size_t> m_components;
    // The values a hard constraint allows every element of an array, see uniqueDomainsUnsat
    struct UniqueDomain final {
        size_t constraint;  // Index of the constraint on the first element, for its warning
        uint32_t width;  // Of an element
        bool isSigned;
        std::vector<std::pair<uint64_t, uint64_t>> ranges;  // Keys of the values, in order
    };
    std::unordered_map<std::string, std::vector<UniqueDomain>> m_uniqueDomains;
    std::string m_uniqueDomainName;  // Of the array unique_range() adds values to
    // Variable name and constraint of each pin_frozen()
    std::vector<std::pair<std::string, std::string>> m_frozenPins;
    // Of each disable_soft_guarded() of this setup, in order: the hidden solver variable of
    // whether its soft constraints are kept, and the numbers of those, soft constraints and dist
    // picks
    struct GuardedDisable final {
        std::string guardVar;
        std::vector<uint32_t> softIds;
    };
    std::vector<GuardedDisable> m_guardedDisables;
    std::unordered_map<std::string, std::string> m_guardedVars;  // Text kept by to its variable
    // Bit of the hidden solver variable of the guard of each, kept across setups as the variables
    // stay registered
    std::deque<CData> m_guardedBits;
    std::vector<std::string> m_guardedPins;  // Their pins, see nextGuarded
    std::vector<std::string> m_tables;  // Body of each table
    std::vector<std::string> m_tableHeads;  // Head of each definition: parameter, value sort
    std::vector<std::string> m_tableNames;  // Name of each, kept by merge_nested()
    std::vector<uint8_t> m_tableNeeds;  // Of each, see TableNeeds
    std::unordered_multimap<size_t, size_t> m_tableIds;  // Own tables by hash of head and body
    std::string m_tablePrefix;  // Suffix of its tables' names, see nested_into()
    size_t m_tablesMerged = 0;  // Objects nested_into() named since clearConstraints()
    // While its constraints are set up to be merged, the randomizer all objects of the solve
    // merge into, and its path there, see nested_into()
    VlRandomizerState* m_nestedIntop = nullptr;
    std::string m_nestedPath;
    size_t m_pendingTablesHash = 0;  // Of the tables table_end() named for the next constraint
    std::vector<size_t> m_constraintTablesHash;  // Per hard constraint, of the tables it calls
    // The tables being built, innermost last, as an entry's value may read another
    struct TableBuilder final {
        std::string head;  // See m_tableHeads
        int indexWidth;  // Of the key
        bool positional;  // Whether the keys are the positions 0, 1, ... in order, none missing
        uint8_t needs;  // See TableNeeds
        std::vector<std::string> keys;
        std::vector<std::string> values;
    };
    std::vector<TableBuilder> m_tableBuilders;
    // Arrays clear_elem_vars() named since clearConstraints()
    std::set<std::string> m_elemVarsCleared;
    // Associative and fixed-size arrays registered since clearConstraints(), each constraint
    // naming one registering it. A solve does not resize an associative array (IEEE 1800-2023
    // 18.4), and one resizing arrays of a fixed-size array is followed by clearConstraints().
    // Ordered, as clear_struct_arr() drops the members of struct array elements by name prefix.
    std::map<std::string, const void*> m_arraysRegistered;
#ifdef VL_DEBUG
    static std::atomic<uint64_t> s_arrayElemsRecorded;  // Array elements all states recorded
#endif
    const VlQueue<CData>* m_randmodep = nullptr;  // rand_mode state;
    const VlQueue<CData>* m_static_randmodep = nullptr;  // Static rand_mode state (shared)
    std::unordered_set<std::string> m_staticVars;  // Names of static rand vars
    VlRandomStringKeys m_stringKeys;  // String keys of associative arrays, see stringKeyOrdinal
    int m_index = 0;  // Internal counter for key generation
    std::set<std::string> m_randcVarNames;  // Names of randc variables for cyclic tracking
    // Enum domain per variable: a Bool SMT term over '__Ve', asserted for each element.
    // A string literal from the generated code, so the pointer stays valid.
    std::map<std::string, const char*> m_enumDomains;
    // SMT literals of previously used values per randc variable element, keyed by its solver
    // term (exclusion-based cycling)
    std::map<std::string, std::set<std::string>> m_randcUsedValues;
    std::set<std::string> m_randcSuppressed;  // Terms of exhausted randc cycles to restart
    // Per randc var, hash of its constraints when its history was valid
    std::unordered_map<std::string, size_t> m_randcConstraintHashes;
    // Names of the static randc variables, whose cycles all objects of their class share
    std::set<std::string> m_randcStaticNames;
    // A solve-before operand: bits [lsb, lsb + width) of a variable or array element, all if
    // width is 0
    struct SolveBeforeRef final {
        std::string name;
        IData lsb;
        IData width;
    };
    std::vector<std::pair<SolveBeforeRef, SolveBeforeRef>>
        m_solveBefore;  // Solve-before ordering pairs (before, after)
    // Bits [lo, hi) of a variable or array element that a solve-before operand orders
    struct SolveBeforeBits final {
        const VlRandomVar* rootp;  // Variable or array element
        const VlRandomVar* arrayp;  // Array of an array element, else nullptr
        IData lo;  // First bit
        IData hi;  // Bit after the last
    };
    // Array elements that solve-before pairs name, as variables of their solver terms
    std::map<std::string, std::shared_ptr<const VlRandomVar>> m_solveBeforeElems;
    // Arrays of the array elements that solve-before pairs name
    std::map<std::string, const VlRandomVar*> m_solveBeforeArrays;
    bool m_checkOnly = false;  // Set for randomize(null)
    mutable bool m_persisted = false;  // This call solved over the persistent base
    bool m_spreadFailed = false;  // A solver failure cut this call's spreading short
    bool m_warnedSpreadFailed = false;  // Warned of a spreading cut short
    bool m_spreadCut = false;  // This call's solution is not spread, see resolveFresh
    std::string classKey() const;  // Of this object's class, for warnings once per class
    bool m_warnedSpreadBroke = false;  // Warned of a spreading that broke the solver
    // The pause of spreading after it broke the solver. A copy of the object spreads afresh.
    struct SpreadPause final {
        uint32_t skips = 0;  // Later calls that do not spread
        uint32_t length = 0;  // Calls the last break paused spreading for
        bool now = false;  // This call does not spread
        SpreadPause() = default;
        SpreadPause(const SpreadPause&) {}
        SpreadPause& operator=(const SpreadPause&) {
            skips = 0;
            length = 0;
            now = false;
            return *this;
        }
    };
    SpreadPause m_spreadPause;
    bool m_uniqueLazy = false;  // Uniqueness groups are solved lazily, see refineUnique
    // Members of null handles constraints may read, by solver name, with their source names
    std::vector<std::pair<std::string, std::string>> m_nullReads;
    // Why this randomize() fails without solving, e.g. a constraint reading one of them;
    // empty if it does not
    std::string m_failPending;
    const char* m_failFilename = nullptr;  // Where the cause is
    uint32_t m_failLinenum = 0;  // And line
    bool m_failWarned = false;  // The cause was reported where it was found
    bool m_sizeSolve = false;  // Set for the solve of array sizes before the final solve
    bool m_sizeSolved = false;  // The sizes are solved, so the final solve is next
    // Of a phased solve of sizes, the values it chose of the scalars ordered before its last
    // layer, which the final solve keeps (see solvePhases)
    std::map<std::string, std::string> m_sizeLayerValues;  // SMT term -> value literal
    uint64_t m_sizeLayerCall = 0;  // VlRandomizeCall::stamp() of the call that kept them
    // Of this final solve, those values as soft constraints (see relaxSoftConstraints)
    std::vector<std::string> m_keptLayerPins;
    std::vector<bool> m_keptLayerPinKept;  // Of m_keptLayerPins, those the relaxation kept
    std::unordered_set<std::string> m_keptLayerVars;  // Of this final solve, those variables
    bool m_keepSizes = false;  // This solve keeps sizes over the limit, see boundSizes
    std::unordered_map<std::string, IData> m_sizeStarts;  // Size variables' values before
    std::unordered_set<std::string> m_resized;  // See markResized
    // Function argument variable solved in an earlier round (IEEE 1800-2023 18.5.11)
    struct FuncArgRound final {
        std::string name;  // Solver name of the variable
        int round;  // Solve round that solves it
        const char* sizeName;  // See FuncArgRoundSpec
        std::string pin;  // Constraint fixing its solved value, once its round is over
        std::string sizePin;  // Of an array of a size the solve chooses, fixing the size
        bool array = false;  // Its pin fixes the elements of an array
    };
    std::vector<FuncArgRound> m_funcArgRounds;  // Function argument variables
    int m_funcRound = 0;  // Current solve round
    int m_funcRoundLast = 0;  // Final solve round
    bool funcPreRound() const { return m_funcRound < m_funcRoundLast; }
    void keepRoundValues(const VlRandomVar& var);  // Keep var's value before a round sets it
    static void keepValues(const VlRandomVar& var, KeptValues& valuesr);
    void keepVars(KeptValues& valuesr) const;
    void setValues(const KeptValues& values) const;
    // The solver variables and constraints of the objects of rand class handles (see
    // merge_nested), by the handle's path: names added, and names disabled
    std::map<std::string, std::pair<std::vector<std::string>, std::vector<std::string>>> m_nested;
    // Of those names disabled, the ones not since solved by another merged object's registration
    std::unordered_set<std::string> m_nestedFrozen;
    bool m_nestedBusy = false;  // Merging the objects of rand class handles (see nested_busy)
    // First key of the unique arrays of merged randomizers (see merge_nested)
    static constexpr uint32_t s_mergedUniqueKey = 1U << 31;
    // While merging, the names of the variables registered here, by their storage
    std::unordered_map<const void*, std::string> m_nestedNames;
    // An array, by the storage of its first element and its shape, so a struct member array
    // is not taken for an array of the structs it is the first element of
    struct NestedArrayKey final {
        const void* datap;
        int width;
        int dimension;
        bool operator==(const NestedArrayKey& other) const {
            return datap == other.datap && width == other.width && dimension == other.dimension;
        }
    };
    struct NestedArrayKeyHash final {
        size_t operator()(const NestedArrayKey& key) const {
            size_t h = std::hash<const void*>{}(key.datap);
            h ^= std::hash<int>{}(key.width) + 0x9e3779b9 + (h << 6) + (h >> 2);
            h ^= std::hash<int>{}(key.dimension) + 0x9e3779b9 + (h << 6) + (h >> 2);
            return h;
        }
    };
    // Likewise of the arrays (see nestedArrayKey)
    std::unordered_map<NestedArrayKey, std::string, NestedArrayKeyHash> m_nestedArrayNames;
    // Whether array 'name', registered here as var, has an element, then its key in keyr
    bool nestedArrayKey(const std::string& name, const VlRandomVar& var,
                        NestedArrayKey& keyr) const;
    // Forget the name here of variable 'name', var, see m_nestedNames
    void eraseNestedName(const std::string& name, const VlRandomVar& var);
    // The path of the first object on the way whose merges are keyed (see nested_into), under
    // which the objects merged after it are keyed, or empty
    std::string m_nestedKeyTop;
    // The objects merged into this randomizer since clearConstraints(), by their randomizers,
    // so an object reached again, through another handle or path, is merged once (see
    // nested_seen)
    std::unordered_set<const VlRandomizerState*> m_nestedSeen;
    // And the keys of the objects merged under keys from each such path, in reach order
    std::unordered_map<std::string, std::vector<std::string>> m_nestedChains;
    // The paths clear_nested() cleared since clearConstraints(), whose reads it clears
    std::vector<std::string> m_nestedCleared;
    // The name here of variable 'fromName' of a merged randomizer, registered if new
    std::string mergeVar(const VlRandomizerState& from, const std::string& fromName,
                         const std::string& path, std::vector<std::string>& addedr);
    // Into bindingsr, the binding of each element of from's scalar array fromName, as its
    // constraints name it under path, to that of the array registered here as name, also into
    // boundr
    void mergeScalarBindings(const VlRandomizerState& from, const std::string& fromName,
                             const std::string& path, const std::string& name,
                             std::string& bindingsr,
                             std::unordered_map<std::string, std::string>& boundr);
    // Of the row chains of a merged randomizer (see merge_nested), those whose selectors dists
    // draw, its variables named here as renames names them
    void mergeRowChains(const VlRandomizerState& from,
                        const std::unordered_map<std::string, std::string>& renames);
    // Register the elements of array 'fromName' of a merged randomizer as of array 'name'
    void mergeArrayElements(const VlRandomizerState& from, const std::string& fromName,
                            const std::string& name);
    // The name here of a variable of a merged randomizer
    static std::string renamedVar(const std::unordered_map<std::string, std::string>& renames,
                                  const std::string& name);
    // Whether name, or a variable it is a member of, as a struct is registered as its members
    // (see modifyMembers), has rand_mode off (see set_var_disabled)
    bool isDisabledName(const std::string& name) const;
    bool isFrozenVar(const std::string& name,
                     const VlRandomVar& var) const;  // true if this var is currently frozen
    bool hasFrozenVar() const;  // true if any var is currently rand_mode(0)-frozen
    bool spreads() const;  // Whether this call spreads its solution
    // Remove from m_vars, into hiddenr, the frozen arrays of m_heldLookups no constraint of
    // this call names
    void hideUnnamedFrozen(std::map<std::string, std::shared_ptr<const VlRandomVar>>& hiddenr);

    // Structured domains emitted from the original constraint AST. Coordinates are
    // unsigned, with the sign bit flipped for signed variables, so order is monotone.
    struct FastRange final {
        QData lo;
        QData hi;
        QData weight;
        // Per value: the original :/ size dividing the weight, else 1. Range
        // mass: the original := size multiplying the weight, else 1; 0 is 2^64.
        QData scale;
    };
    using FastRanges = std::vector<FastRange>;
    // Ranges read as a FastRanges, held once by all the targets copied from one another, as
    // of variables equal to one another (see fastTargets); assigning makes new ranges, so the
    // ranges held are never changed
    class FastSharedRanges final {
        std::shared_ptr<const FastRanges> m_rangesp;

    public:
        explicit FastSharedRanges(FastRanges ranges)
            : m_rangesp{std::make_shared<const FastRanges>(std::move(ranges))} {}
        FastSharedRanges(std::initializer_list<FastRange> ranges)
            : FastSharedRanges{FastRanges{ranges}} {}
        const FastRanges& get() const { return *m_rangesp; }
        operator const FastRanges&() const { return *m_rangesp; }  // NOLINT
        FastRanges::const_iterator begin() const { return m_rangesp->begin(); }
        FastRanges::const_iterator end() const { return m_rangesp->end(); }
        size_t size() const { return m_rangesp->size(); }
        bool empty() const { return m_rangesp->empty(); }
        const FastRange& front() const { return m_rangesp->front(); }
        const FastRange& back() const { return m_rangesp->back(); }
    };
    struct FastConstraint final {
        void* datap;
        int width;
        bool isSigned;
        bool isSoft;
        bool isDist;
        bool rangeMass = false;  // IEEE 1800-2023 dist: each item weighs as a whole
        bool isEnum;  // This item supplies the complete enum domain
        FastRanges ranges;
        int viewLsb = 0;  // Constant extraction offset in physical storage
        int viewWidth = 0;  // Width before comparison/dist extension
        QData proposal = 0;  // Ordered coordinate of the original procedural draw
        bool hasProposal = false;
        bool always = false;  // A target of any spreading, else of one of many terms
        // Of a target, the index in m_spreadGuards of the guard it is under, else -1; of a
        // guard, whether it starts its chain, whether it is taken when no guard of the chain
        // before it is, as an 'else', and whether only a dist draws its selector (see
        // spread_guard)
        int guard = -1;
        bool chainStart = false;
        bool otherwise = false;
        bool drawn = false;
        bool held = false;  // Of a spreading target of a dist, whose pick holds it
        // Of a row guard or row target (see spread_row_guard), the array, the ordinal of its
        // first element in the array's storage, and of a row target its elements' count
        const void* base = nullptr;
        int ordinal = -1;
        int count = 0;
        // Of a variable wider than 64 bits, an interval of its whole width, from lo to hi,
        // least significant word first (see fast_wide_range)
        bool wide = false;
        std::vector<EData> wideLo{};
        std::vector<EData> wideHi{};
    };
    // An element of an array: its storage, and its ordinal in it
    struct ElemKey final {
        const void* base;
        int ordinal;
        bool operator==(const ElemKey& other) const {
            return base == other.base && ordinal == other.ordinal;
        }
    };
    struct ElemKeyHash final {
        size_t operator()(const ElemKey& key) const {
            return std::hash<const void*>{}(key.base) ^ (static_cast<size_t>(key.ordinal) << 1);
        }
    };
    struct FastDomain final {
        const VlRandomVar* varp = nullptr;
        int viewLsb = 0;
        int viewWidth = 0;
        bool isSigned = false;
        bool covered = false;
        QData pinMask = 0;
        QData pinBits = 0;
        bool pinConflict = false;
        FastRanges ranges;
        const FastConstraint* distp = nullptr;
        // Of a variable wider than 64 bits, described past its low 64 bits: its values from
        // wideLo to wideHi, least significant word first
        bool wide = false;
        std::vector<EData> wideLo{};
        std::vector<EData> wideHi{};
    };
    // A scalar's values by its range constraints, to tie it to when spreading
    struct FastTarget final {
        FastSharedRanges ranges;  // In the constraints' ordered coordinates
        int width;
        bool isSigned;
        QData count;  // Values in ranges
    };
    void fastTargets(std::unordered_map<const void*, FastTarget>& targetsr, bool many,
                     const std::vector<bool>* activeGuardsp) const;
    // Of each of m_spreadGuards, whether the values its scalar is tied to, in tied, select it
    std::vector<bool> activeGuards(const std::unordered_map<const void*, QData>& tied) const;
    static QData fastTargetValue(VlRNG& rngr, const FastTarget& target);
    static FastRanges fastRecoded(const FastTarget& target, bool isSigned);
    static bool fastSameRanges(const FastRanges& ranges, const FastRanges& others);
    std::vector<FastConstraint> m_fastConstraints;
    // Of a variable of m_enumDomains whose elements are enums of at most 32 bits, their
    // values, see enum_range()
    std::unordered_map<std::string, FastRanges> m_enumRanges;
    std::vector<FastConstraint> m_spreadConstraints;  // See spread_begin
    std::vector<std::pair<const void*, const void*>> m_spreadAliases;  // See spread_alias
    bool m_aliasesOn = false;  // Solving the layers of an order, which m_spreadAliases narrow
    struct Defined final {
        const void* varp;  // The variable marked
        std::vector<const void*> readps;  // The random variables it is a function of
        bool alias;  // It equals readps' only variable
    };
    std::vector<Defined> m_defined;  // See spread_defined
    std::vector<const void*> m_opaque;  // See spread_opaque
    mutable std::unordered_set<const void*> m_definedCache;  // See definedVars
    mutable bool m_definedValid = false;  // m_definedCache is of m_defined as it is
    const std::unordered_set<const void*>& definedVars() const;
    std::vector<FastConstraint> m_spreadGuards;  // See spread_guard
    std::vector<FastConstraint> m_rowGuards;  // See spread_row_guard
    std::vector<std::string> m_rowGuardNames;  // Of the selector array of each of m_rowGuards
    std::vector<FastConstraint> m_rowTargets;  // See spread_row_begin
    // Of each array named, of each row by its first index, or of all its elements, -1, those a
    // sum constrains, with the variable and its element or -1 the sum equals, if any, else an
    // empty name (see spread_sum)
    using SumKey = std::pair<std::string, int64_t>;
    struct SumHint final {
        SumKey total;  // The variable and its element or -1 the sum equals, if named
        int width = 0;  // Of the sum, whose value wraps in it
        bool isSigned = false;  // Whether the sum is signed
        bool known = false;  // Whether the sum equals a constant, value
        QData value = 0;
    };
    std::map<SumKey, SumHint> m_spreadSums;  // Ordered, the rows of each array together
    // Of a solve keeping sizes, the range of each size the constraints bound below the limit,
    // within the limit together, which spreading ties it within (see boundSizes)
    std::unordered_map<std::string, FastRange> m_sizeRanges;
    // The values the dists drew (see solveDist), by the solver term of each dist expression
    std::unordered_map<std::string, QData> m_distValues;
    // The constraints fast_range adds to the last of
    enum class FastLast : uint8_t { FAST, SPREAD, GUARD, ROW_GUARD, ROW_TARGET };
    FastLast m_fastLast = FastLast::FAST;
    // A rand array whose elements its constraints read only one at a time, each against
    // constants, so they are sampled here rather than solved (see native_begin)
    struct NativeArray final {
        int width;  // Of its elements
        bool isSigned;
        std::vector<FastConstraint> items;  // Its constraints, in order, datap unused
        // Write each element from a sampler, or tell whether every element fits a domain
        std::function<void(const std::function<QData()>&)> fill;
        std::function<bool(const FastRanges&)> check;
        // A setter of the elements it holds now, back into it
        std::function<std::function<void()>()> keep;
    };
    std::unordered_map<const void*, NativeArray> m_nativeArrays;  // By its storage
    FastConstraint* m_nativeLastp = nullptr;  // The constraint native_range adds to
    // Variables of native arrays registered for every randomize(), as fixed-size ones are,
    // out of the solve until the next one sets up its constraints
    std::vector<std::pair<std::string, std::shared_ptr<const VlRandomVar>>> m_nativeHidden;
    std::vector<const void*> m_nativeOrder;  // Its keys, in the order registered
    bool m_fastDisabled = false;  // At least one original item cannot be represented
    static bool fastPinned(const FastConstraint& constraint);
    static bool fastView(FastDomain& domain);
    // Whether var, of rand_mode off, holds constraint by the value it keeps
    static bool fastHolds(const FastConstraint& constraint, const VlRandomVar& var);
    bool fastDomains(std::vector<FastDomain>& domains, std::unordered_map<void*, size_t>& indices);
    // Return -1 for fallback, 0 for an empty domain, 1 for a sampled solution.
    int nextFast(VlRNG& rngr);
    // Draw the values of a solve with no constraint in force, see nextSolve; false if not such
    bool nextFree(VlRNG& rngr);
    static FastRanges fastIntersect(const FastRanges& a, const FastRanges& b);
    // The values of a not in b, both sorted and disjoint
    static FastRanges fastSubtract(const FastRanges& a, const FastRanges& b);
    static FastRanges fastUnion(FastRanges ranges);
    static bool solverSamplesOn();
    // A native array's domain and retained distribution, as nextFast forms a scalar's
    static void nativeDomain(const NativeArray& array, FastRanges& rangesr,
                             const FastConstraint*& distpr);
    void nativeFill(VlRNG& rngr);
    // Give the bits freeBits() registered random values, after a solve
    void freeFill(VlRNG& rngr);
    bool nativeCheck() const;
    template <typename T, size_t N_MaxSize>
    static T& nativeElem(VlQueue<T, N_MaxSize>& array, size_t index) {
        return array.atWrite(static_cast<int32_t>(index));
    }
    template <typename T, std::size_t N_Depth>
    static T& nativeElem(VlUnpacked<T, N_Depth>& array, size_t index) {
        return array[index];
    }
    template <typename T_Array>
    void nativeArray(T_Array& array, int width, bool isSigned) {
        const auto it = m_nativeArrays.find(&array);
        if (it != m_nativeArrays.end()) return;
        m_nativeOrder.push_back(&array);
        NativeArray& entry = m_nativeArrays[&array];
        entry.width = width;
        entry.isSigned = isSigned;
        T_Array* const arrayp = &array;
        entry.fill = [arrayp](const std::function<QData()>& sample) {
            const size_t size = arrayp->size();
            for (size_t i = 0; i < size; ++i) nativeElem(*arrayp, i) = sample();
        };
        entry.check = [arrayp, width, isSigned](const FastRanges& ranges) {
            const size_t size = arrayp->size();
            for (size_t i = 0; i < size; ++i) {
                QData key = static_cast<QData>(nativeElem(*arrayp, i)) & VL_MASK_Q(width);
                if (isSigned) key ^= QData{1} << (width - 1);
                if (std::none_of(ranges.begin(), ranges.end(), [key](const FastRange& range) {
                        return range.lo <= key && key <= range.hi;
                    })) {
                    return false;
                }
            }
            return true;
        };
        entry.keep = [arrayp]() -> std::function<void()> {
            std::vector<std::decay_t<decltype(nativeElem(*arrayp, 0))>> values;
            values.reserve(arrayp->size());
            for (size_t i = 0; i < arrayp->size(); ++i) values.push_back(nativeElem(*arrayp, i));
            return [arrayp, values]() {
                for (size_t i = 0; i < values.size() && i < arrayp->size(); ++i) {
                    nativeElem(*arrayp, i) = values[i];
                }
            };
        };
    }
    static bool fastSample(VlRNG& rngr, const FastRanges& domain, const FastConstraint* distp,
                           QData& valuer);

    // PRIVATE METHODS
    void randomConstraint(std::ostream& os, VlRNG& rngr, int bits,
                          const std::vector<std::string>* layerVarsp = nullptr);
    // Fetch the model and write it into the registered variables.
    bool applyModel(VlSolverSession& sess);
    // Read the model and write it into the variables, or hold it in *m_heldModelp if set;
    // false if unreadable
    bool applyModelImp(VlSolverSession& sess);
    // The variable holding an array's size when the size is random, else nullptr
    const VlRandomVar* sizeVarp(const VlRandomVar& varr) const;
    // The element name a select of varr with these index terms names, as ArrayInfo names it
    bool elementName(const VlRandomVar& varr, std::vector<std::string> indices,
                     std::string& elementr) const;
    // Reads a (get-value) reply answering requested elements and variables, the arrays in
    // wholep asked whole. One of a value of a form not read sets *fallbackp, writing nothing
    bool parseModel(std::istream& is, size_t requested,
                    const std::unordered_set<std::string>* wholep = nullptr,
                    bool* fallbackp = nullptr);
    // Keep each lower 32-bit key word intact and pad to the stored key width.
    // Name of the element of struct array 'name' at 'indices' of 'idxWidths' bits
    static std::string structElementName(const std::string& name,
                                         const std::vector<IData>& indices,
                                         const std::vector<size_t>& idxWidths) {
        std::ostringstream oss;
        oss << name;
        for (size_t i = 0; i < indices.size(); ++i) {
            oss << '.' << std::hex << std::setw(int(idxWidths[i] / 4)) << std::setfill('0')
                << static_cast<int>(indices[i]);
        }
        return oss.str();
    }
    static std::string assocStructKeySuffix(const std::vector<size_t>& words, size_t idxWidth) {
        std::ostringstream oss;
        for (size_t i = 0; i < words.size(); ++i) {
            if (i) oss << std::setw(8) << std::setfill('0');
            oss << std::hex << static_cast<int>(words[i]);
        }
        std::string result = oss.str();
        result.insert(result.begin(), int(idxWidth / 4) - result.size(), '0');
        return result;
    }
    // A model held, not written: the reply asking the variables, and the arrays asked whole
    struct HeldModel final {
        std::string reply;
        size_t requested = 0;
        std::unordered_set<std::string> whole;
    };
    // What the checks after a relaxation build its session again with (see checkLevel0), kept
    // by the solve
    struct RelaxLift final {
        std::vector<std::string> asserts;  // The softs held and kept
        std::vector<std::string> kept;  // The softs kept alone
        std::vector<std::string> defs;  // The names of the softs
        // The model of the check of the hard constraints alone, without a limit, held, and
        // whether it is the solution: no soft kept after it but those holding in it
        HeldModel held;
        bool solved = false;
        // Checks after it were limited, as its hard constraints are slow: so is the solve's
        bool bounded = false;
        bool direct = false;  // Of a flat solve of slow hard constraints: checked at level 0
    };
    // Assert the maximal compatible soft-constraint set onto the open session.
    // Return SAT when processing succeeded; UNKNOWN or FAIL never drops a soft constraint.
    // hard: the solve has a hard constraint (constraints, unique); flat: of a flat solve, not of
    // a phase
    VlSolverStatus relaxSoftConstraints(VlSolverSession& sess,
                                        const std::function<void()>& rebuild, bool hard, bool flat,
                                        RelaxLift& lift);
    // The softs a relaxation asserts, to build its session again (see relaxRebuilt)
    struct RelaxAsserted final {
        std::vector<const std::string*> heldps;  // Held, asserted as hard ones
        std::vector<std::string> names;  // Of the softs, if named
        std::vector<const std::string*> namedps;  // The soft each of names is defined as
        std::vector<const std::string*> keptps;  // Kept so far
    };
    // Check the hard constraints and the softs kept of a relaxation alone, measuring their work,
    // and set the limit of its later checks of softs from it (see relaxSoftConstraints)
    VlSolverStatus relaxHard(VlSolverSession& sess, const std::function<void()>& rebuild,
                             const RelaxAsserted& asserted, uint64_t usualLimit, bool flat,
                             RelaxLift& lift, const std::string* pendingp, bool& modelr,
                             bool& heldr, int& pendingr);
    HeldModel* m_heldModelp = nullptr;  // applyModelImp holds the model here, if set
    // The limit sized from the work of the hard constraints alone
    static uint64_t relaxWorkLimit(uint64_t usual, uint64_t work);
    // The solver's work so far, in its resource units, workUnknown if it does not report it
    static uint64_t solverWork(VlSolverSession& sess);
    // End a relaxation under a limit for the checks without it after it (see
    // relaxSoftConstraints)
    void relaxSettled(VlSolverSession& sess, const RelaxAsserted& asserted, bool flat,
                      RelaxLift& lift);
    // The soft constraints and dist picks the last relaxation kept
    std::vector<std::string> keptTerms() const;
    // Assert them
    void emitKept(std::ostream& os) const;
    // Before checks after a relaxation under a limit, which are limited or of what the session
    // learned: the scopes pushed under the limit popped, the softs kept asserted in a scope of
    // their own; nothing if none is left (see relaxSettled)
    void unlimitedSession(VlSolverSession& sess, const RelaxLift& lift);
    // Build the session again at level 0 and check it without a limit
    VlSolverStatus checkLevel0(VlSolverSession& sess, const RelaxLift& lift,
                               const std::function<void()>& rebuild);
    // Before checks with assumptions after a relaxation (sizes, sums drawn first, free
    // members): its scopes popped and the softs kept asserted in a scope, by z3's incremental
    // solver, which decides any check with assumptions; of slow hard constraints, under the
    // usual limit: the level to build the session again from if cut short (see relaxedEnd),
    // else -1
    int relaxedChecks(VlSolverSession& sess, const RelaxLift& lift);
    // After them: the limit lifted; whether cut short, the solve's next check then building
    // the session again (see checkFree)
    bool relaxedEnd(VlSolverSession& sess, RelaxLift& lift, int level, VlSolverStatus status);
    // Build the session again at level 0, the softs held and kept asserted, without a limit
    void unlimitedLevel0(VlSolverSession& sess, const RelaxLift& lift,
                         const std::function<void()>& rebuild);
    // Whether soft holds in the current model, in holdsr; false if the reply cannot be read
    static bool softHolds(VlSolverSession& sess, const std::string& soft, bool& holdsr);
    // Build the session of a relaxation again, after a check cut short: rebuild() asserts the
    // constraints, then the softs asserted follow, under the same limit
    void relaxRebuilt(VlSolverSession& sess, const std::function<void()>& rebuild,
                      const RelaxAsserted& asserted);
    // Warn once of the soft or dist pick of number id that a relaxation could not decide
    void warnUndecided(VlSolverSession& sess, uint32_t id, bool drop);
    void softSite(uint32_t id, const char* filename, uint32_t linenum, uint32_t column, bool pick);
    const SoftSite& softSite(uint32_t id) const;  // The site registered for id
    // Warn once of the item at filename, linenum and column with msg
    static void warnSite(VlSolverSession& sess, const char* filename, uint32_t linenum,
                         uint32_t column, const char* msg);
    // Drop of softps[done..] those that conflict with the constraints and the softs kept,
    // see there; allHoldr when all those left are kept, as the last model satisfies them
    VlSolverStatus dropConflicting(VlSolverSession& sess, std::vector<const std::string*>& softps,
                                   size_t done, bool& allHoldr);
    // Whether the last model satisfies each soft softps[idxs[k]], in holdsr[k], read from a
    // (get-value) reply; false if the reply is not one of a value of each
    bool softsHold(VlSolverSession& sess, const std::vector<const std::string*>& softps,
                   const std::vector<size_t>& idxs, std::vector<bool>& holdsr);
    // Indices of the "__Va<N>" literals named by (get-unsat-assumptions).
    std::vector<int> readUnsatAssumptions(VlSolverSession& sess);
    bool reportUnsatSetup(VlSolverSession& sess, const std::vector<std::string>& uniqueExprs);
    void reportUnsatCore(VlSolverSession& sess);
    void warnUnsatConstraint(size_t n) const;
    using UniqueRanges = std::vector<std::pair<uint64_t, uint64_t>>;  // Keys, in order
    // The values each array of a uniqueness group, sorted names, may take: what all the domains
    // registered for it allow. False when an array has none, so may take any value
    bool uniqueAllowed(const std::vector<std::string>& names,
                       std::vector<UniqueRanges>& allowedr) const;
    // Whether a uniqueness group has more elements than values for them, in an array or in all
    bool uniqueDomainsUnsat() const;
    // Into m_components, the component of each variable a constraint names: the variables a
    // hard or soft constraint, a dist, a dist pick, a uniqueness group or a solve-before pair
    // names are of one component, so no constraint of another one constrains them
    void buildComponents();
    // The component of variable name (an m_vars key), as buildComponents() found it: the
    // same for each variable of a component, numbered in the order of their first names;
    // noComponent if no constraint names it
    static constexpr size_t noComponent = std::numeric_limits<size_t>::max();
    size_t componentOf(const std::string& name) const {
        const auto it = m_components.find(name);
        return it == m_components.end() ? noComponent : it->second;
    }
    // For the solve of array sizes, bound the sizes of the arrays of each uniqueness group to
    // the values for them, each array and all together
    void addUniqueSizeBounds(std::vector<std::string>& exprs) const;
    // The values the randc element of a solver term may not take in this solve
    const std::set<std::string>* randcExcludedValues(const std::string& term) const;
    // Emit randc exclusion constraints; false if none
    bool emitRandcExclusions(std::ostream& os) const;
    // Variables and elements of arrays whose values the solver sampler draws, see checkFree
    using FreeElements = std::vector<std::pair<const VlRandomVar*, int>>;
    FreeElements freeElements() const;
    VlSolverStatus checkFree(VlRNG& rngr, VlSolverSession& sess, const FreeElements& elements,
                             RelaxLift& lift, const std::function<void()>& rebuild);
    void recordRandcValues();  // Record solved randc values for future exclusion
    // Restart the exhausted randc cycles of a solve unsatisfiable with exclusions
    bool restartExhaustedRandc(VlSolverSession& sess);
    // Restart the probed randc elements if none of their exclusions can hold
    bool restartUnheldRandc(VlSolverSession& sess, std::vector<bool> probed, bool refine,
                            std::vector<bool>& restartr);
    size_t hashConstraints(const std::vector<std::string>& extras) const;
    // What hashConstraints() hashes, but for the tables a constraint calls, of which their hash,
    // in full, so two sets of constraints, variables and keys with one hash are told apart
    std::string constraintsKey(const std::vector<std::string>& extras) const;
    // Register a read for candidate(), of the storage at datap, and name it
    std::string addCandidate(const void* datap, int width, const std::string& value);
    // Whether the object objp, by its address as dynamic_cast<const void*> gives it, is in the
    // random set of this randomize(), or of one it is merged into (see nested_into); of the
    // objects of its own randomize() if own
    bool inRandomSet(const void* objp, bool own = false) const;
    // Register, for each read through a non-rand class handle (see candidate()) since the last
    // call, whose storage no variable of the solve has, of an object in the random set, of a
    // member active and not randc, a variable of its own, once for each storage; a randc one is
    // its value, warned of
    void resolveObjectReads();
    // Remove the reads through 'path' registered here, see clear_nested()
    void clearNestedReads(const std::string& path);
    // Restart the randc cycles whose constraints changed, or keep them if keep
    void restartChangedRandc(const std::vector<std::string>& extras, bool keep);
    // The solver terms keying the used values of the elements of a randc variable
    void randcTerms(const std::string& name, std::vector<std::string>& termsr) const;
    bool nextRandomize(VlRNGReseeds& rngr, bool checkOnly, bool sizeSolve = false);
    bool nextSolve(VlRNGReseeds& rngr, bool checkOnly, bool sizeSolve);
    // nextSolve() of a final solve after disable_soft_guarded()
    bool nextGuarded(VlRNGReseeds& rngr);
    // "(distinct ...)" expression per unique-constrained array, of the large groups only of
    // nearly as many elements as values, and not in preferredp, if fullOnly, but none of those
    // listed in lazyp
    std::vector<std::string>
    buildUniqueExprs(std::vector<std::pair<uint32_t, uint64_t>>* lazyp, bool fullOnly = false,
                     const std::unordered_set<uint32_t>* preferredp = nullptr) const;
    bool uniqueNearlyFull(uint32_t key, uint64_t elements) const;
    bool refineUnique(std::vector<std::pair<uint32_t, uint64_t>>& lazyr, int round,
                      std::vector<std::string>& exprsr, VlSolverSession& sess,
                      bool& refinedr) const;
    // The uniqueness groups whose values are not drawn, see preferredGroups
    std::unordered_set<uint32_t> preferredGroups();
    // Pin the elements of each lazily solved uniqueness group, see drawUnique
    size_t drawUnique(VlRNG& rngr, const std::vector<std::pair<uint32_t, uint64_t>>& lazy,
                      const std::unordered_set<uint32_t>& preferred,
                      std::vector<std::string>& exprsr) const;
    uint64_t solverBits() const;
    uint64_t boundedLimit() const;
    // Start the session again with the constraints of uniqueExprs and the soft constraints and
    // dist picks the relaxation kept, under the same limit, as after a check cut short
    void emitRetained(VlSolverSession& sess, const std::vector<std::string>& uniqueExprs);
    // Call f(var, elements) for each variable to solve, with its elements, 1 for a scalar
    template <typename T_Func>
    void forEachSolved(T_Func f) const {
        for (const auto& var : m_vars) {
            f(*var.second, var.second->dimension()
                               ? var.second->countMatchingElements(m_arr_vars, var.first)
                               : 1);
        }
    }
    void warnDistCut(VlSolverSession& sess, const std::vector<const DistSite*>& sites,
                     size_t from);
    // Add constraints that the names of a variable registered under several have one value
    void addAliasExprs(std::vector<std::string>& exprsr) const;
    static std::string aliasExpr(const std::string& name, const std::string& otherName);
    void emitDefines(std::ostream& os) const;
    // Of upper_bound(), of the variable at datap
    void upperBound(const void* datap, int bits);
    // Declares the variables, each, unless whole, as wide as an upper bound leaves it (see
    // upper_bound)
    void emitDeclares(std::ostream& os, bool pinCurrent, bool whole = false) const;
    void emitKeySets(std::ostream& os) const;  // Associative array reads, see key_set()
    void emitChainDefines(std::ostream& os) const;
    void emitAsserts(std::ostream& os, const std::vector<std::string>& extras, bool named) const;
    // A flat solve's logic, variables and constraints, and randc exclusions
    // false if no randc exclusions were emitted
    bool emitFlat(std::ostream& os, const std::vector<std::string>& uniqueExprs,
                  bool randcExclusions = true) const;
    // The constraints extras, asserted as emitAsserts does
    void emitExtraAsserts(std::ostream& os, const std::vector<std::string>& extras) const;
    // Whether this solve is made over the session's persistent base (+verilator+solver+persist)
    bool persists(VlSolverSession& sess) const;
    // A solve's logic, variables and constraints over the persistent base: (re)built if it does
    // not fit them, then those it lacks in a new scope. Extras and randc exclusions follow.
    void emitOverBase(VlSolverSession& sess, const char* logicp, bool constArrays) const;
    // A flat solve built again from nothing, as after a (reset)
    void emitFresh(VlSolverSession& sess, const std::vector<std::string>& uniqueExprs);
    // With +verilator+solver+persist+check, whether the values a solve over the persistent base
    // wrote satisfy its constraints in a fresh solver, as a constraint left from another solve
    // would not show in the solve's own status; warns if not
    void checkPersisted(VlSolverSession& sess, const std::vector<std::string>& uniqueExprs);
    // Solves over one persistent base before it is built again, which bounds what the solver
    // keeps from them
    static constexpr uint64_t persistBaseSolves = 4096;
    // Whether the constraints have constant arrays, outside the restricted logics
    bool usesConstArrays() const;
    // (set-logic logicp), after any option the solver needs for constant arrays, if
    // constArrays
    static void emitSetLogic(std::ostream& os, const char* logicp, bool constArrays);
    bool nextFlat(VlRNG& rngr, VlSolverSession& sess, const std::vector<std::string>& uniqueExprs);
    // Whether this solve gave a size the constraints might leave unbounded
    bool sizeMaybeUnbounded() const;
    // Keep the sizes the constraints leave unbounded; false if the solver failed
    bool boundSizes(VlSolverSession& sess, const std::vector<std::string>& uniqueExprs,
                    std::vector<std::string>& boundedr, RelaxLift& lift,
                    const std::function<void()>& rebuild);

    // --- UniGen2 (a near-uniform constrained randomization sampler) fields ---
    // Implementation based on the following paper:
    // "On Parallel Scalable Uniform SAT Witness Generation", Chakraborty et al.

    using Witness = std::map<std::string, std::map<int, std::string>>;  // One sampled solution

    // Sample one random solution. False if a sample couldn't be produced
    bool unigen2(VlRNG& rngr, VlSolverSession& sess, const std::vector<std::string>& uniqueExprs);
    // Find out how finely to cut the solution space, and what cell size to accept
    bool estimateParameters(VlSolverSession& sess, VlRNG& rngr);
    // Collect up to `bound` different solutions of whatever is asserted right now.
    // diversifyRngp adds a randomization step that spreads the solutions apart
    int bsat(VlSolverSession& sess, size_t bound, std::vector<Witness>& witnesses,
             VlRNG* diversifyRngp = nullptr);
    // Add `bits` random XOR equations, which cut the solution space into cells holding
    // roughly 1/2**bits of all the solutions
    void unigenXors(std::iostream& os, VlRNG& rngr, int bits);
    // Draw a cell and refill the batch of solutions from it
    bool generateSamples(VlSolverSession& sess, VlRNG& rngr);
    // The variables of the chains of guards
    std::set<std::string> chainVarNames() const;
    // The variables no constraint couples to another
    std::set<std::string> aloneVarNames() const;
    // Move those's values from witness toward a uniform draw, the others kept
    void moveAlone(VlRNG& rngr, VlSolverSession& sess, const std::vector<std::string>& uniqueExprs,
                   Witness& witness);
    // Spread those again, the others kept at the values of witness
    void respreadChains(VlRNG& rngr, VlSolverSession& sess,
                        const std::vector<std::string>& uniqueExprs, const Witness& witness);
    // Copy one solution into the SV variables
    void writeBackWitness(const Witness& witness);

    // UniGen2: sampling state
    struct Unigen2State final {
        std::vector<Witness> loThreshWitnesses;  // Consumable batch of solutions: loThresh random
                                                 // picks out of the cell BSAT enumerated
        std::vector<std::pair<std::string, int>> bsatOrder;  // (var, element) query order
        bool isLargeSpace = false;  // Large solution space (more than 61 * 2^10 solutions)
        // Below properties are what estimateParameters worked out, kept until the constraints
        // change so the expensive search is not repeated on every call.
        bool paramsValid = false;  // Whether the values below are set
        size_t paramHash = 0;  // Constraint set they were computed for
        std::string paramKey;  // That set in full, see constraintsKey
        bool abv = false;  // Its cells are enumerated with QF_ABV (see unigen2)
        int hashBits = 0;  // How many XOR equations to cut the space with
        int loThresh = 0;  // Smallest usable cell, and how many samples to take
        int hiThresh = 0;  // First cell size counted as too big
        uint64_t rngReseeds = 0;  // rngr.reseeds() as of the last call
        int lastSuccessI = -1;  // Hash-bit count that worked last time, -1 if none
    };
    Unigen2State m_ug2;
    // Of the randomizer of the object this one, of a 'randomize() with', is a copy of, whose
    // samples it draws from while of the same constraints, see shareSamples
    Unigen2State* m_ug2Sharedp = nullptr;
    // The arrays whose dists an earlier solve drew one by one, with the pause of testing them for
    // fixed values (see distFixed). Whether they are tested can change the values drawn after
    // them, so these are of this object, or that it is a copy of, since it was reseeded, and none
    // are kept once its random state was saved (see VlRNGReseeds::saved)
    struct DistPause final {
        uint32_t skips = 0;  // Later solves that do not test them
        uint32_t length = 0;  // Solves the last test, in vain, paused them for
        bool vain = false;  // Of a layer, its last spreading ran out
    };
    struct DistPauses final {
        uint64_t rngReseeds = 0;  // rngr.reseeds() they are of
        std::unordered_map<std::string, DistPause> arrays;  // By name
        // The solve-before layers whose spreading ran out of checks or of work twice in a row, by
        // their first variable, with the pause of it: it would likely do so again (see
        // solvePhaseValues)
        std::unordered_map<std::string, DistPause> layers;
    };
    DistPauses m_distPauses;
    DistPauses* m_distPausesSharedp = nullptr;  // As m_ug2Sharedp, those of its object
    DistPauses& distPauses() { return m_distPausesSharedp ? *m_distPausesSharedp : m_distPauses; }

    // Bits [lsb, lsb + width) of element elem of a variable, steered by solveDiversity
    struct PinTerm final {
        const VlRandomVar* varp;  // Variable
        int elem;  // Element index, as for emitElement
        int lsb;  // Lowest bit
        int width;  // Number of bits
        int root;  // Index of the whole variable or element it is part of
        int value0 = 0;  // Lowest bit of the value it is pinned to
        // Of a row chain's selector or a target of the branch it takes, the chain's number
        // (see RowTies), and whether it is the selector, else -1
        int row = -1;
        bool rowSelector = false;
        // Of an element of the group of a sum (see spread_sum), the value it is tied to, drawn
        // with the group's
        bool targeted = false;
        QData target = 0;
    };
    // Of the row chains of m_rowGuards (see spread_row_guard): the value each selector that is
    // a whole term is tied to, and the range each element of a row a branch it takes targets
    // is, each with the number of its chain, its first guard
    struct RowTie final {
        QData value;
        int chain;
    };
    struct RowTarget final {
        FastTarget target;
        int chain;
        bool dist;  // Of a dist, whose pick holds it, so not tied
    };
    struct RowTies final {
        std::unordered_map<ElemKey, RowTie, ElemKeyHash> selectors;
        std::unordered_map<ElemKey, RowTarget, ElemKeyHash> targets;
    };
    // The element of an array a whole term of it is, by the ordinal of its storage, which
    // the elements' registration order need not be; false for a term of no such element
    static bool termElement(const PinTerm& term, ElemKey& keyr);
    // Of each term of a row chain, its chain, and whether it is the selector; a target of a
    // dist is held at the value the dist's pick keeps, so is not tied, and leaves termsr
    static void markRowTerms(std::vector<PinTerm>& termsr, const RowTies& ties);
    // Into tiesr, the selector of each row chain tied, drawn as drawGuards draws a scalar one,
    // but with each element of a row a branch targets counted, and by the value a dist drew
    // for a selector only a dist draws, and the targets of the branch it takes
    void drawRowGuards(VlRNG& rngr, const std::vector<PinTerm>& terms,
                       const std::unordered_map<const void*, FastTarget>& unguarded,
                       RowTies& tiesr) const;
    // Number of values of ranges, sorted and disjoint, of a variable of at most 63 bits
    static QData rangesCount(const FastRanges& ranges);
    // The values the unguarded targets of the array at basep allow each element, else all
    static FastRanges rowDomain(const std::unordered_map<const void*, FastTarget>& unguarded,
                                const void* basep, int width);
    // Of a row chain whose selector no dist draws, its guards chainBegin to end, the branch
    // taken into branchr, each by its share of the solutions; false if none has any
    bool pickRowShare(VlRNG& rngr, const std::vector<FastRanges>& branchValues, size_t chainBegin,
                      size_t end, const std::vector<std::vector<size_t>>& guardTargets,
                      const std::unordered_map<const void*, FastTarget>& unguarded,
                      size_t& branchr) const;
    // Into tiedr, the values the selectors of the chains of m_spreadGuards that are whole
    // terms of 'terms' are tied to, drawn so that each branch is taken as often as its share
    // of the solutions: the selector's values taking it, times, for each variable a branch
    // targets, the values allowed it, by unguarded outside the chain, to the power of its terms
    void drawGuards(VlRNG& rngr, const std::vector<PinTerm>& terms,
                    const std::unordered_map<const void*, FastTarget>& unguarded,
                    std::unordered_map<const void*, QData>& tiedr) const;
    // Whether name is of a variable holding the sizes of the elements of an array of arrays
    static bool isElemSizesName(const std::string& name);
    // Whether the hard constraints give every array size of a solve of sizes a single value,
    // with no array of arrays whose element sizes are solved later
    bool sizesFixed() const;
    // Move the solution towards random values the constraints allow; uniqueExprsp, for a
    // flat solve, lets the solution be found again in a fresh session. Whether it wrote values
    bool solveDiversity(VlRNG& rngr, VlSolverSession& sess,
                        const std::set<std::string>* fixedp = nullptr,
                        const std::vector<std::string>* uniqueExprsp = nullptr);
    // Whether this solve draws a dist by weight, see solveDist
    bool distDraws() const;
    // Whether the dist is drawn after the last relaxation of the soft constraints
    bool distKept(const DistSite& site) const;
    // Record, into m_distValues, the value of site a dist drew
    void recordDistValue(const DistSite& site, const DistWords& value);
    // Draw the dists by weight against the solver (see solveDist)
    // deferredr: the values of the draws are not written yet, but held by the solver's model,
    // which the spreading starts from (see distWritten)
    VlSolverStatus solveDist(VlRNG& rngr, VlSolverSession& sess,
                             std::vector<std::string>& assertedr, bool& deferredr);
    // The dists solveDist draws
    std::vector<const DistSite*> distSites() const;
    // Write the values of the draws solveDist left for a spreading that wrote none
    void distWritten(VlSolverSession& sess, const std::vector<std::string>& asserted);
    // The dists whose draws the values written before a later draw hold (see solveDist)
    size_t m_distWitnessed = 0;
    uint64_t m_modelWrites = 0;  // Models applyModel() wrote, see solveDiversity
    // The solver checks a solveDist() may still take, and the literals it declared
    struct DistChecks final {
        int left;
        int lits;
        // The literal of the last draw kept, asserted before the next command, so its model,
        // which holds every draw kept, can still be read while it is pending (see solveDist)
        std::string pending;
    };
    // A first trial of a dist: a bucket and a value of it, of its words
    struct DistPick final {
        size_t bucket = 0;
        DistWords value;
    };
    // Why a dist was drawn less than by its weights: out of checks, or no trial of a value
    // in the bucket kept held a solution
    enum class DistCut : uint8_t { NONE, CHECKS, POINT };
    // Check pred with the dist draws kept, which it joins if it holds, see solveDist
    static VlSolverStatus distProbe(VlSolverSession& sess, const std::string& pred,
                                    DistChecks& checksr);
    // The first trial of each dist, checked together, see solveDist
    static VlSolverStatus distBatch(VlRNG& rngr, VlSolverSession& sess,
                                    const std::vector<const DistSite*>& sites, DistChecks& checksr,
                                    std::vector<DistPick>& picksr,
                                    std::vector<std::string>& assertedr);
    // Of an array whose dists solveDist draws one by one, to test them for fixed values
    struct DistArray final {
        std::unordered_map<std::string, std::string> written;  // Its values before, by term
        size_t agreed = 0;  // The draws in a row leaving those values
        size_t checks = 0;  // The solver checks those took
        size_t doubt = 1;  // Times distFixedMin, those it is tested after
    };
    std::unordered_map<std::string, DistArray>
    distArrays(const std::vector<const DistSite*>& sites);
    static bool distAgrees(const DistSite& site, const DistPick& kept, const std::string& written);
    // The sites from first of array, if the constraints fix them all, see solveDist
    std::vector<size_t> distFixed(VlSolverSession& sess, const std::vector<const DistSite*>& sites,
                                  size_t first, const DistArray& array);
    // Write the values of a model of the draws kept, after them; the session is built again
    // if the check is cut short (see solveDist)
    VlSolverStatus distWrite(VlSolverSession& sess, DistChecks& checksr,
                             const std::vector<std::string>& asserted, bool& writtenr, bool defer);
    // Draw one dist, first trying replayp if given, see solveDist
    static VlSolverStatus distSample(VlRNG& rngr, VlSolverSession& sess, const DistSite& site,
                                     const DistPick* replayp, DistChecks& checksr, DistCut& cutr,
                                     std::vector<std::string>& assertedr, DistPick& keptr);
    // Moves the current model's values of terms towards random ones (see solveDiversity);
    // true if the model current after it holds them, still to be read. Into *endp if set, how it
    // ended, its work then bounded by diversityLayerWork.
    enum class SpreadEnd : uint8_t { ENDED, UNSETTLED, RAN_OUT };
    bool spreadTerms(VlRNG& rngr, VlSolverSession& sess, std::vector<PinTerm> terms,
                     const std::vector<std::string>* uniqueExprsp, SpreadEnd* endp = nullptr);
    // A variable, and its element by its first index, or -1 for all of it
    using VarRowKey = std::pair<const VlRandomVar*, int64_t>;
    struct VarRowKeyHash final {
        size_t operator()(const VarRowKey& key) const {
            return std::hash<const VlRandomVar*>{}(key.first) ^ std::hash<int64_t>{}(key.second);
        }
    };
    // Of spreadTerms, the terms of the group of a sum (see spread_sum)
    struct SumGroup final {
        const SumHint* hintp = nullptr;  // Its hint, see m_spreadSums
        std::vector<PinTerm> terms;
    };
    // Of sumTotals, how a variable a group sums to is drawn: as the sum of count values of
    // the elements' ranges, within those every group summing to it makes up, lo to hi
    struct TotalDraw final {
        size_t count;
        FastTarget elems;
        QData lo;
        QData hi;
    };
    // Of totals (see sumTotals), the draw of the variable or element term, if a whole one
    static const TotalDraw*
    sumTotalOf(const std::unordered_map<VarRowKey, TotalDraw, VarRowKeyHash>& totals,
               const PinTerm& term);
    // A value of draw, within the ranges of ownp, if any, as the sum of values drawn of its
    // elements' ranges, so as likely as the ways they make it up, if one of a few fits; else
    // a uniform one
    static QData drawTotal(VlRNG& rngr, const TotalDraw& draw, int width, const FastTarget* ownp);
    // Whether the sum of hint of count values of ranges, of width bits and signed if isSigned,
    // in the constraints' ordered coordinates, may wrap
    static bool sumWraps(const FastRanges& ranges, bool isSigned, int width, size_t count,
                         const SumHint& hint);
    // Whether value is in ranges, sorted and disjoint
    static bool inRanges(const FastRanges& ranges, QData value);
    // Into partsr, count values in ranges, sorted and disjoint, totalling total, if such
    // values make it up: of the excess over the lowest value, or past half its most of its
    // complement over the values reflected, a uniform draw of all such, exact while count
    // times that excess is small (see compositionMaxCells), else a uniform one of its
    // compositions in the ranges' hull (stars and bars) that fits, if one of a few does; else
    // one drawn part by part, not uniformly, each within what the others can still make up.
    // Whether the parts drawn make up the total within the ranges, which those of ranges with
    // holes drawn part by part may not
    static bool drawComposition(VlRNG& rngr, const FastRanges& ranges, size_t count, QData total,
                                std::vector<QData>& partsr);
    // Into partsr, a draw of drawComposition, exactly: counting the ways each number of parts
    // makes up each excess
    static void drawCompositionExact(VlRNG& rngr, const FastRanges& ranges, size_t count,
                                     QData excess, std::vector<QData>& partsr);
    // Out of termsr, the whole elements of each group of a sum (see spread_sum), into groupsr,
    // in the order of their first terms
    void takeSumGroups(std::vector<PinTerm>& termsr, std::vector<SumGroup>& groupsr) const;
    // The values an element may take, each of a weight: pieces of consecutive values, each
    // value of its piece's weight, and the pieces' total weight
    struct ValuePiece final {
        QData first;
        QData count;
        double weight;  // Of each value
    };
    struct ValueWeights final {
        std::vector<ValuePiece> pieces;
        double total = 0;  // Of all values
    };
    // Into valuesr, a value of each of weights, together totalling total, drawn with odds of
    // the product of their weights among all such values: exactly while count times the
    // total is small (see compositionMaxCells), else by a chain of moves keeping the total,
    // whose odds tend to those (see prePinSums); false if no values found made it up
    static bool drawWeightedComposition(VlRNG& rngr, const std::vector<ValueWeights>& weights,
                                        QData total, std::vector<QData>& valuesr);
    // Into valuesr, count values of weights, whose values are two runs of consecutive values
    // apart, together totalling total, drawn as drawWeightedComposition's exact draw: how many
    // values each run holds, and their sum, by the weight of all the ways of making those up
    // (see gappedMaxCells), then which values those are, of each run alone; false if the
    // runs are more than two, no values make up total, or counting would take too long
    static bool drawGappedComposition(VlRNG& rngr, const ValueWeights& weights, size_t count,
                                      QData total, std::vector<QData>& valuesr);
    // Of the values of weights of runs of consecutive values apart (see drawGappedComposition),
    // a run: its pieces from its least value, as excess over it, how many values it may hold,
    // and of each number of values it holds, of each excess, the logarithm of the weight of
    // the ways of making it up
    struct GappedRun final {
        QData lo = 0;
        QData len = 0;  // Of consecutive values
        ValueWeights excess;
        size_t most = 0;  // Values it may hold
        std::vector<std::vector<double>> ways;
    };
    // Into runsr, the runs of weights, of count values totalling total, with how many values
    // each may hold: false unless two, the values make up total, and the ways of each are few
    // enough to count (see gappedMaxCells)
    static bool gappedRuns(const ValueWeights& weights, size_t count, QData total,
                           std::vector<GappedRun>& runsr);
    // Into run.ways, the ways of run, of one more value at a time
    static void gappedWays(GappedRun& run);
    // Into the values valuesr of run r, as runOf gives them, its held values making up excess
    // over its least, one at a time, each by its weight and the ways of the rest
    static void drawRunValues(VlRNG& rngr, const GappedRun& run, size_t r, size_t held,
                              QData excess, const std::vector<size_t>& runOf,
                              std::vector<QData>& valuesr);
    // Of each sum equal to a constant, the elements of a group of its (see spread_sum) drawn
    // before the solve, each by the weights of its dist, else uniformly in the ranges its
    // constraints against constants allow, together making up the constant, and kept, with
    // m_prePinned, if the constraints hold them all: then the number of literals __Vpre<k>
    // the session's last check assumed, holding them, else 0
    size_t prePinSums(VlRNG& rngr, VlSolverSession& sess, RelaxLift& lift,
                      const std::function<void()>& rebuild, bool& heldr);
    // The elements prePinSums kept, which no draw or spreading changes
    std::set<std::pair<const VlRandomVar*, int>> m_prePinned;
    // Of each sum prePinSums kept, the assertion of its values, asserted again by a session
    // built again (see emitFresh)
    std::vector<std::string> m_prePinAsserts;
    std::unordered_set<std::string> m_prePinnedTerms;  // Their solver terms
    // Into totalsr, of the variable, or its element, each of groups sums to, its draw, where
    // the sums cannot wrap
    void sumTotals(const std::vector<SumGroup>& groups,
                   std::unordered_map<VarRowKey, TotalDraw, VarRowKeyHash>& totalsr) const;
    // The terms of groups, into termsr, each group's tied to a random composition, within the
    // ranges their constraints against constants allow (see fastTargets), of the sum the
    // solver's current model gives it; false if the reply asking for it is unusable
    bool sumTargets(VlRNG& rngr, VlSolverSession& sess, const std::vector<SumGroup>& groups,
                    std::vector<PinTerm>& termsr);
    // Find a random solution again in a fresh session, after spreading kept nothing
    void resolveFresh(VlRNG& rngr, VlSolverSession& sess,
                      const std::vector<std::string>& uniqueExprs, uint64_t limit);
    // Assume literals __Va<first>... (one per term) with keep, dropping conflicting ones until SAT
    // A row chain's selector dropped drops the targets of its row with it, and the chain's
    // number into droppedRowsp
    bool assumeDropping(VlRNG& rngr, VlSolverSession& sess, const std::string& keep, int first,
                        const std::vector<PinTerm>& terms, std::vector<bool>& droppedr,
                        int& checksLeftr, std::vector<bool>* guessedp = nullptr,
                        std::vector<int>* slotIdsp = nullptr, int* satisfiedLeftp = nullptr,
                        std::unordered_set<int>* droppedRowsp = nullptr);
    // Values of a (get-value) reply asking for terms, in order, each of its term's width and in
    // either SMT-LIB 2.6 literal notation; an error reply is warned of, or with errorp given
    // left there
    bool readValues(VlSolverSession& sess, const std::vector<PinTerm>& terms,
                    std::vector<std::string>& valuesr, std::string* errorp = nullptr);
    // Layers of the solve...before variables and parts of them in dependency order
    bool buildSolveLayers(std::vector<std::vector<std::string>>& layersr);
    // SMT logic for a flat or UniGen2 session
    const char* solverLogic() const;
    bool tablesNeed(uint8_t needs) const;  // Whether a table needs any of 'needs' (TableNeeds)
    // The variable or array element a solve...before name names, nullptr if none
    const VlRandomVar* solveBeforeVarp(const std::string& name);
    // Resolve a solve-before operand to its bits, false if it names none
    bool solveBeforeBits(const SolveBeforeRef& ref, SolveBeforeBits& bitsr);
    // Logic of a solve of the variables of layers, phase by phase, QF_BV where it may be
    const char* phasedLogic(const std::vector<std::vector<std::string>>& layers);
    // Key of the constraints for the choice of logic of a phased solve (see solvePhases)
    size_t phasedProbeKey() const;
    bool nextPhased(VlRNG& rngr, VlSolverSession& sess,
                    const std::vector<std::string>& uniqueExprs);
    bool solvePhases(VlRNG& rngr, VlSolverSession& sess,
                     const std::vector<std::vector<std::string>>& layers,
                     const std::vector<std::string>& uniqueExprs);
    bool solvePhaseValues(VlSolverSession& sess, VlRNG& rngr,
                          const std::vector<std::string>& layerVars,
                          std::map<std::string, std::string>& solvedValuesr);
    // Whether every variable of the layer is one this final solve keeps
    bool layerKept(const std::vector<std::string>& layerVars);
    // Whether any of the variables is an array
    bool layerHasArray(const std::vector<std::string>& layerVars);
    // Whether to sample a phase, from how often its trials have been satisfiable; counts the
    // calls that skip sampling and restarts the counts when sampling is tried again
    bool sampleWorthwhile(const std::vector<std::string>& phaseVars);
    // Rejection-sample a phase's scalars from the kept solver base
    VlSolverStatus sampleLayer(VlSolverSession& sess, VlRNG& rngr,
                               const std::vector<std::string>& phaseVars,
                               std::map<std::string, std::string>* valuesp);
    // Phased solve: trials a kept base makes per phase before building a fresh one
    static constexpr int phaseSampleTries = 32;
    // Calls without trials before a phase whose trials rarely fit is sampled again
    static constexpr int phaseSampleRetry = 128;
    // Trials after which a phase's counts are halved
    static constexpr int phaseSampleWindow = 8 * phaseSampleTries;
    // How often a phase's trials were satisfiable, keyed by the phase's first variable
    struct PhaseSampleStats final {
        uint64_t tries = 0;  // Recent trials
        uint64_t accepts = 0;  // Satisfiable trials among them
        uint64_t skips = 0;  // Calls since the last trials that rebuilt the phase without them
    };
    std::unordered_map<std::string, PhaseSampleStats> m_phaseSampleStats;
    // The key a part of a variable or element is named by, or empty for another term
    std::string partTermKey(const std::string& term) const;
    // The variable or element a phase term names, with its key, or nullptr
    const VlRandomVar* phaseTermKey(const std::string& term, std::string& keyr) const;
    // The 'randomize() with' call this state solves, if any
    InlineCall* inlineCallp() {
        return !s_inlineCalls.empty() && s_inlineCalls.back().ownerp == this
                   ? &s_inlineCalls.back()
                   : nullptr;
    }
    // Write a solved value, kept if the call's constraints name its variable
    void setSolved(const VlRandomVar& var, const std::string& idx, const std::string& value);
    bool readPhaseValues(VlSolverSession& sess, const std::string& terms,
                         std::map<std::string, std::string>& solvedValuesr);
    bool parsePhaseValues(std::istream& is, const std::string& terms,
                          std::map<std::string, std::string>& solvedValuesr);
    // Record whether a constraint reads a member of a null handle
    void nullReadCheck(const std::string& constraint, const char* filename, uint32_t linenum);

public:
    // CONSTRUCTORS
    // Defined in verilated_random.cpp, as inline they make every file including this one
    // compile the construction, copy and destruction of all the members
    VlRandomizerState();
    ~VlRandomizerState();
    VlRandomizerState(const VlRandomizerState&);

    // METHODS
    // Draw the samples of sourcep, a randomizer this one is a copy of for a call, while of the
    // same constraints: those drawn are drawn from sourcep's, as by sourcep, so not again by
    // its next call or copy (see unigen2)
    void shareSamples(VlRandomizerState* sourcep) {
        m_ug2Sharedp = sourcep ? &sourcep->m_ug2 : nullptr;
        m_distPausesSharedp = sourcep ? &sourcep->m_distPauses : nullptr;
    }

    // Ordinal naming a string key of an associative array to the solver: its characters, however
    // many, are no fixed-width index, so keys are numbered as first met, never sharing a number
    QData stringKeyOrdinal(const std::string& key) { return m_stringKeys.ordinal(key); }
    /// Start one original, univariate constraint, bound to the actual SV storage.
    template <typename T>
    void fast_begin(T& var, int width, bool isSigned, bool isSoft, bool isDist, bool rangeMass,
                    bool isEnum, int viewLsb, int viewWidth) {
        m_fastConstraints.push_back(
            {&var, width, isSigned, isSoft, isDist, rangeMass, isEnum, {}});
        m_fastConstraints.back().viewLsb = viewLsb;
        m_fastConstraints.back().viewWidth = viewWidth;
        m_fastLast = FastLast::FAST;
    }
    /// Of a hard constraint that scalars first and second of one width are equal: one takes the
    /// ranges of the other when spreading ties it, or a trial draws it (see fastTargets)
    template <typename T_First, typename T_Second>
    void spread_alias(T_First& first, T_Second& second) {
        m_spreadAliases.emplace_back(&first, &second);
    }
    /// Start one univariate constraint, as fast_begin, of a member through class handles, or
    /// of each element of an array, var, which is not sampled, but whose ranges narrow the
    /// values spreading ties it to: of any spreading if always, else of one of many terms;
    /// if guarded, only under the last guard started (see spread_guard)
    template <typename T>
    void spread_begin(T& var, int width, bool isSigned, bool isSoft, bool always, bool guarded,
                      int viewLsb, int viewWidth) {
        m_spreadConstraints.push_back({&var, width, isSigned, isSoft, false, false, false, {}});
        m_spreadConstraints.back().viewLsb = viewLsb;
        m_spreadConstraints.back().viewWidth = viewWidth;
        m_spreadConstraints.back().always = always;
        // A guarded target with no guard started is under none taken
        if (guarded) {
            m_spreadConstraints.back().guard
                = m_spreadGuards.empty() ? -2 : static_cast<int>(m_spreadGuards.size()) - 1;
        }
        m_fastLast = FastLast::SPREAD;
    }
    /// Mark the last spreading target started as of a dist, whose kept pick holds its
    /// variable: under its guard taken, spreading many terms does not tie the variable
    void spread_held() { m_spreadConstraints.back().held = true; }
    /// Mark var, a random variable a hard constraint equates to a function of random values
    /// that the random variables reads are among, or if alias, to the variable reads is: then
    /// spreading may leave it to follow them (see definedVars)
    template <typename T, typename... T_Reads>
    void spread_defined(bool alias, const T& var, const T_Reads&... reads) {
        // Of a setup, after clearConstraints() made the cache invalid
        m_defined.push_back({&var, {static_cast<const void*>(&reads)...}, alias});
    }
    /// Mark var, a random variable a hard constraint equates to a value read through a handle or
    /// a function call, which may read any variable: then spreading leaves no variable reading
    /// it, directly or through others, to follow (see definedVars)
    template <typename T>
    void spread_opaque(const T& var) {
        m_opaque.push_back(&var);
    }
    /// Start the condition of a branch of an if / else if chain of constraints on the scalar
    /// var, whose ranges (fast_range) select the branch: the first of the chain if first, and
    /// the branch taken when no branch before it is, as an 'else', if otherwise. Spreading of
    /// many terms ties var first, to a value taking each branch as often as its share of the
    /// solutions, and the targets started under the branch it takes (see spread_begin). If
    /// drawn, only a dist of var draws it, as the shares do not count the solutions.
    template <typename T>
    void spread_guard(T& var, int width, bool isSigned, bool first, bool otherwise, bool drawn) {
        m_spreadGuards.push_back({&var, width, isSigned, false, false, false, false, {}});
        m_spreadGuards.back().chainStart = first;
        m_spreadGuards.back().otherwise = otherwise;
        m_spreadGuards.back().drawn = drawn;
        m_fastLast = FastLast::GUARD;
    }
    /// Start the condition of a branch of an if / else if chain of constraints, under a foreach,
    /// on elem, the element of the row of the foreach of array, named name, whose ranges
    /// (fast_range) select the branch, as spread_guard: the first of the chain if first, and
    /// the branch taken when no branch before it is, as an 'else', if otherwise. Its targets
    /// are those of the row started under it (see spread_row_begin). If drawn, only a dist of
    /// each element draws it, the value of which it is tied to.
    template <typename T_Array, typename T>
    void spread_row_guard(T_Array& array, T& elem, const std::string& name, int width,
                          bool isSigned, bool first, bool otherwise, bool drawn) {
        m_rowGuards.push_back({&elem, width, isSigned, false, false, false, false, {}});
        FastConstraint& guard = m_rowGuards.back();
        guard.chainStart = first;
        guard.otherwise = otherwise;
        guard.drawn = drawn;
        guard.base = &array;
        guard.ordinal = static_cast<int>(
            (reinterpret_cast<const char*>(&elem) - reinterpret_cast<const char*>(&array))
            / sizeof(T));
        m_rowGuardNames.push_back(name);
        m_fastLast = FastLast::ROW_GUARD;
    }
    /// Start one univariate constraint of each of the count elements of row, of array, under
    /// the last row guard started (see spread_row_guard), which narrows the values spreading
    /// many terms ties them to, if the selector takes that branch; of a dist if isDist, whose
    /// pick holds the elements, which are then not tied
    template <typename T_Array, typename T_Row>
    void spread_row_begin(T_Array& array, T_Row& row, int count, int width, bool isSigned,
                          bool isDist) {
        m_rowTargets.push_back({&row, width, isSigned, false, isDist, false, false, {}});
        FastConstraint& target = m_rowTargets.back();
        target.guard = m_rowGuards.empty() ? -2 : static_cast<int>(m_rowGuards.size()) - 1;
        target.base = &array;
        target.ordinal = static_cast<int>(
            (reinterpret_cast<const char*>(&row) - reinterpret_cast<const char*>(&array))
            / (sizeof(T_Row) / count));
        target.count = count;
        m_fastLast = FastLast::ROW_TARGET;
    }
    /// Mark the elements of the array named name, all of them if whole, else those of its row
    /// 'row' (by its first index), as constrained by their sum, of sumWidth bits and signed if
    /// sumSigned, equal to an expression: spreading ties them to a random composition of the
    /// sum they have in the solution (see spreadTerms). The expression is the unsigned rand
    /// variable named totalName, if not empty: all of it if totalWhole, else its element
    /// totalRow, which spreading ties to a value the elements make up.
    void spread_sum(const std::string& name, bool whole, IData row, const std::string& totalName,
                    bool totalWhole, IData totalRow, IData sumWidth, bool sumSigned,
                    bool totalKnown, QData totalValue) {
        m_spreadSums.emplace(
            std::make_pair(name, whole ? -1 : static_cast<int64_t>(row)),
            SumHint{std::make_pair(totalName, totalWhole ? -1 : static_cast<int64_t>(totalRow)),
                    static_cast<int>(sumWidth), sumSigned, totalKnown, totalValue});
    }
    /// Add an interval, its weight and the weight's scale to the current constraint.
    void fast_range(QData lo, QData hi, QData weight, QData scale) {
        if (lo <= hi && weight) {
            FastConstraint& constraint = m_fastLast == FastLast::FAST ? m_fastConstraints.back()
                                         : m_fastLast == FastLast::SPREAD
                                             ? m_spreadConstraints.back()
                                         : m_fastLast == FastLast::GUARD ? m_spreadGuards.back()
                                         : m_fastLast == FastLast::ROW_GUARD ? m_rowGuards.back()
                                                                             : m_rowTargets.back();
            if (!scale && !constraint.rangeMass) {
                // An original :/ cardinality of 2^64, which a spreading target does without
                if (m_fastLast == FastLast::FAST) m_fastDisabled = true;
            } else {
                constraint.ranges.push_back({lo, hi, weight, scale});
            }
        }
    }
    /// Start one constraint of a native array's elements (see SolverScalarArrayVisitor),
    /// unless the solver samples
    template <typename T, size_t N_MaxSize>
    void native_begin(VlQueue<T, N_MaxSize>& array, int width, bool isSigned, bool isSoft,
                      bool isDist, bool rangeMass) {
        nativeBegin(array, width, isSigned, isSoft, isDist, rangeMass);
    }
    template <typename T, std::size_t N_Depth>
    void native_begin(VlUnpacked<T, N_Depth>& array, int width, bool isSigned, bool isSoft,
                      bool isDist, bool rangeMass) {
        nativeBegin(array, width, isSigned, isSoft, isDist, rangeMass);
    }
    template <typename T_Array>
    void nativeBegin(T_Array& array, int width, bool isSigned, bool isSoft, bool isDist,
                     bool rangeMass) {
        if (solverSamplesOn()) return;
        nativeArray(array, width, isSigned);
        for (auto it = m_vars.begin(); it != m_vars.end();) {
            if (it->second->VlRandomVar::datap(0) == &array) {
                m_nativeHidden.emplace_back(*it);
                it = m_vars.erase(it);
            } else {
                ++it;
            }
        }
        m_nativeArrays[&array].items.push_back(
            {nullptr, width, isSigned, isSoft, isDist, rangeMass, false, {}});
        m_nativeLastp = &m_nativeArrays[&array].items.back();
    }
    /// Add an interval, its weight and the weight's scale to the current native constraint
    void native_range(QData lo, QData hi, QData weight, QData scale) {
        if (m_nativeLastp && lo <= hi && weight)
            m_nativeLastp->ranges.push_back({lo, hi, weight, scale});
    }
    /// Whether the array's elements are sampled natively, not solved, in this randomize()
    template <typename T_Array>
    bool native_on(const T_Array& array) const {
        return m_nativeArrays.count(&array);
    }
    /// Record a single-range procedural pick at its original evaluation point.
    template <typename T>
    void fast_dist_pick(T& var, QData bits) {
        // Count original descriptors, including empty ones, before soft pruning.
        // Storage alone cannot identify which RHS produced a multi-dist pick.
        FastConstraint* pickp = nullptr;
        for (FastConstraint& constraint : m_fastConstraints) {
            if (!constraint.isDist || constraint.datap != &var) continue;
            if (pickp) return;
            pickp = &constraint;
        }
        if (!pickp) return;
        pickp->proposal = bits & VL_MASK_Q(pickp->viewWidth);
        if (pickp->isSigned) pickp->proposal ^= QData{1} << (pickp->viewWidth - 1);
        pickp->hasProposal = true;
    }
    /// Snapshot a state queue's membership set; duplicates never add probability.
    template <typename T, size_t N_MaxSize>
    void fast_queue(const VlQueue<T, N_MaxSize>& queue, bool exclude) {
        FastConstraint& constraint = m_fastConstraints.back();
        const QData mask = VL_MASK_Q(constraint.viewWidth);
        const QData sign = constraint.isSigned ? QData{1} << (constraint.viewWidth - 1) : 0;
        FastRanges ranges;
        ranges.reserve(queue.size());
        for (const T& value : queue) {
            const QData key = (static_cast<QData>(value) & mask) ^ sign;
            ranges.push_back({key, key, 1, 1});
        }
        ranges = fastUnion(std::move(ranges));
        if (!exclude) {
            constraint.ranges = std::move(ranges);
            return;
        }
        QData next = 0;
        for (const FastRange& range : ranges) {
            if (next < range.lo) constraint.ranges.push_back({next, range.lo - 1, 1, 1});
            if (range.hi == mask) return;
            next = range.hi + 1;
        }
        constraint.ranges.push_back({next, mask, 1, 1});
    }
    /// Keep the solver path when any original constraint item is unsupported.
    void fast_disable() { m_fastDisabled = true; }
    /// Of the constraint fast_begin started, of a variable wider than 64 bits, the interval of
    /// its whole width from lo to hi
    template <std::size_t N_Words>
    void fast_wide_range(const VlWide<N_Words>& lo, const VlWide<N_Words>& hi) {
        FastConstraint& constraint = m_fastConstraints.back();
        constraint.wide = true;
        constraint.wideLo.assign(lo.data(), lo.data() + N_Words);
        constraint.wideHi.assign(hi.data(), hi.data() + N_Words);
    }

    // Finds the next solution satisfying the constraints
    bool next(VlRNGReseeds& rngr);
    // Validate the constraints against the current runtime values of every
    // registered rand variable without picking new ones.
    bool next_check_only(VlRNGReseeds& rngr);
    /// Finds the sizes of the arrays for a final next(), without advancing randc cycles
    bool next_size(VlRNGReseeds& rngr);
    /// Keep the values a successful solve set, which restore_solution sets again after the
    /// basic randomization of the variables not solved, as that may overwrite them
    void keep_solution();
    /// Set the values keep_solution kept
    void restore_solution();
    /// Keep the values and randc cycles before a solve, for end_prior
    void keep_prior();
    /// Set the values and randc cycles keep_prior kept, unless ok
    void end_prior(bool ok);
    /// Continue the randc cycles of another randomizer, which solved for the same object
    void randc_history_from(const VlRandomizerState& other) {
        m_randcUsedValues = other.m_randcUsedValues;
        m_randcConstraintHashes = other.m_randcConstraintHashes;
        m_sizeSolved = other.m_sizeSolved;
    }
    /// Continue the cycles of the static randc variables from the randomizer of their class
    void randc_static_from(const VlRandomizerState& other);
    /// Keep the cycles of the static randc variables in the randomizer of their class
    void randc_static_to(VlRandomizerState& other) const;

    // ---  Process the key for associative array  ---

    // process_key: Handle integral keys (<= 32-bit)
    template <typename T_Key>
    typename std::enable_if<std::is_integral<T_Key>::value && (sizeof(T_Key) <= 4)>::type
    process_key(const T_Key& key, std::string& indexed_name, std::vector<size_t>& integral_index,
                const std::string& base_name, size_t& idx_width) {
        integral_index.push_back(static_cast<size_t>(key));
        indexed_name
            = base_name + "[" + std::to_string(integral_index[integral_index.size() - 1]) + "]";
        idx_width = sizeof(T_Key) * 8;
    }

    // process_key: Handle integral keys (> 32-bit), split into 2 x 32-bit segments
    template <typename T_Key>
    typename std::enable_if<std::is_integral<T_Key>::value && (sizeof(T_Key) > 4)>::type
    process_key(const T_Key& key, std::string& indexed_name, std::vector<size_t>& integral_index,
                const std::string& base_name, size_t& idx_width) {
        constexpr size_t segment_bits = 32;
        constexpr T_Key mask = (static_cast<T_Key>(1) << segment_bits) - 1;
        integral_index.push_back(static_cast<size_t>(key >> segment_bits));
        integral_index.push_back(static_cast<size_t>(key & mask));

        std::ostringstream hex_stream;
        hex_stream << std::hex << key;
        std::string index_string = hex_stream.str();
        index_string.erase(0, index_string.find_first_not_of('0'));
        index_string = index_string.empty() ? "0" : index_string;

        indexed_name = base_name + "[" + index_string + "]";

        idx_width = sizeof(T_Key) * 8;
    }

    // process_key: Handle wide keys (VlWide-like), segment is 32-bit per element
    template <typename T_Key>
    typename std::enable_if<VlIsVlWide<T_Key>::value>::type
    process_key(const T_Key& key, std::string& indexed_name, std::vector<size_t>& integral_index,
                const std::string& base_name, size_t& idx_width) {
        std::ostringstream hex_stream;
        for (size_t i = key.size(); i > 0; --i) {
            const size_t segment_value = key.at(i - 1);
            // Zero padded, so a zero segment is not dropped
            hex_stream << std::hex << std::setw(8) << std::setfill('0') << segment_value;
            integral_index.push_back(segment_value);
        }
        std::string index_string = hex_stream.str();
        index_string.erase(0, index_string.find_first_not_of('0'));
        index_string = index_string.empty() ? "0" : index_string;

        indexed_name = base_name + "[" + index_string + "]";
        idx_width = key.size() * 32;
    }

    // process_key: Handle string key, by its 64-bit ordinal, see stringKeyOrdinal
    template <typename T_Key>
    typename std::enable_if<std::is_same<T_Key, std::string>::value>::type
    process_key(const T_Key& key, std::string& indexed_name, std::vector<size_t>& integral_index,
                const std::string& base_name, size_t& idx_width) {
        process_key(stringKeyOrdinal(key), indexed_name, integral_index, base_name, idx_width);
    }

    // process_key: Unsupported key type fallback
    template <typename T_Key>
    typename std::enable_if<!std::is_integral<T_Key>::value
                            && !std::is_same<T_Key, std::string>::value
                            && !VlIsVlWide<T_Key>::value>::type
    process_key(const T_Key& key, std::string& indexed_name, std::vector<size_t>& integral_index,
                const std::string& base_name, size_t& idx_width) {
        VL_FATAL_MT(__FILE__, __LINE__, "randomize",
                    "Unsupported: Only integral and string index of associative array is "
                    "supported currently.");
    }

    // Mark a variable as rand_mode-disabled: solver keeps it in m_vars
    // (so constraints still reference it) but skips write-back after solving.
    void set_var_disabled(const std::string& name) { m_disabledVars.insert(name); }
    // Record member 'name' of a struct with no rand or randc member, of id 'id'
    void nonRandMember(const std::string& name, std::uint32_t id) {
        m_nonRandMembers.emplace(name, id);
    }
    // A constraint names the members of id 'id'
    void name_member(std::uint32_t id) { m_namedMemberIds.insert(id); }
    void findUnnamedMembers();
    // Clear disabled state for a variable
    void clear_var_disabled(const std::string& name) { m_disabledVars.erase(name); }

    // Drop the registered members of the elements of struct array name, so registering its
    // current elements does not keep members of elements that were removed or reallocated
    void clear_struct_arr(const std::string& name) {
        m_vars.erase(m_vars.lower_bound(name + "."), m_vars.lower_bound(name + "/"));
        m_arraysRegistered.erase(m_arraysRegistered.lower_bound(name + "."),
                                 m_arraysRegistered.lower_bound(name + "/"));
    }

    // The registration of name set aside while its array is sampled natively, see nativeBegin().
    // A linear search, as few arrays of a call are sampled natively.
    std::shared_ptr<const VlRandomVar>* nativeHiddenp(const std::string& name) {
        for (auto& hidden : m_nativeHidden) {
            if (hidden.first == name) return &hidden.second;
        }
        return nullptr;
    }

    // Whether name registers array var itself, not the same-named array of the object a copy
    // was made from, so that the registrations of a copy name only its own arrays
    template <typename T>
    bool isRegistered(const std::string& name, const T& var) const {
        const auto it = m_vars.find(name);
        return it != m_vars.end() && it->second->VlRandomVar::datap(0) == &var;
    }

    // Whether array var was registered as name since clearConstraints(), else record that it is
    bool registeredThisCall(const std::string& name, const void* varp) {
        const auto pair = m_arraysRegistered.emplace(name, varp);
        if (!pair.second && pair.first->second == varp) return true;
        pair.first->second = varp;
        return false;
    }

    // ---  write_var to register variables  ---
    // Register scalar variable (non-struct, basic type)
    template <typename T>
    typename std::enable_if<!VlContainsCustomStruct<T>::value && !IsVlUnpacked<T>::value,
                            void>::type
    write_var(T& var, int width, const std::string& name, int dimension,
              std::uint32_t randmodeIdx = std::numeric_limits<std::uint32_t>::max()) {
        // Registered again when reached through a member object that may have been replaced
        const auto it = m_vars.find(name);
        if (it != m_vars.end() && it->second->datap(0) == &var) return;
        // TODO: make_unique once VlRandomizerState is per-instance not per-ref
        m_vars[name]
            = std::make_shared<const VlRandomVar>(name, width, &var, dimension, randmodeIdx);
    }

    // Register user-defined struct variable by recursively writing members
    template <typename T>
    typename std::enable_if<VlIsCustomStruct<T>::value, void>::type
    write_var(T& var, int width, const std::string& name, int dimension,
              std::uint32_t randmodeIdx = std::numeric_limits<std::uint32_t>::max()) {
        modifyMembers(var, var.memberIndices(), name, randmodeIdx);
    }

    // Register queue of non-struct types
    template <typename T, size_t N_MaxSize>
    typename std::enable_if<!VlContainsCustomStruct<T>::value, void>::type
    write_var(VlQueue<T, N_MaxSize>& var, int width, const char* name, int dimension,
              std::uint32_t randmodeIdx = std::numeric_limits<std::uint32_t>::max()) {
        if (native_on(var)) {  // Sampled, not solved
            // Nor the array of the object a copy was made from, which nativeBegin() missed
            m_vars.erase(name);
            return;
        }
        if (!isRegistered(name, var)) {
            m_vars[name] = std::make_shared<const VlRandomArrayVarTemplate<VlQueue<T, N_MaxSize>>>(
                name, width, &var, dimension, randmodeIdx);
        }
        if (dimension > 0) {
            m_index = 0;
            clear_arr_table(name);
            record_arr_table(var, name, dimension, {}, {});
        }
    }

    // Register queue of structs
    template <typename T, size_t N_MaxSize>
    typename std::enable_if<VlContainsCustomStruct<T>::value, void>::type
    write_var(VlQueue<T, N_MaxSize>& var, int width, const char* name, int dimension,
              std::uint32_t randmodeIdx = std::numeric_limits<std::uint32_t>::max()) {
        clear_struct_arr(name);
        record_struct_arr(var, name, dimension, {}, {}, randmodeIdx);
    }
    // Register unpacked array of non-struct types
    template <typename T, std::size_t N_Depth>
    typename std::enable_if<!VlContainsCustomStruct<T>::value, void>::type
    write_var(VlUnpacked<T, N_Depth>& var, uint32_t width, const std::string& name,
              uint32_t dimension,
              std::uint32_t randmodeIdx = std::numeric_limits<std::uint32_t>::max()) {
        if (native_on(var)) {  // Sampled, not solved
            // Nor the array of the object a copy was made from, which nativeBegin() missed
            m_vars.erase(name);
            return;
        }
        if (registeredThisCall(name, &var)) return;
        if (!isRegistered(name, var)) {
            m_vars[name]
                = std::make_shared<const VlRandomArrayVarTemplate<VlUnpacked<T, N_Depth>>>(
                    name, width, &var, dimension, randmodeIdx);
        }

        if (dimension > 0) {
            m_index = 0;
            clear_arr_table(name);
            record_arr_table(var, name, dimension, {}, {});
        }
    }
    // Register unpacked array of structs
    template <typename T, std::size_t N_Depth>
    typename std::enable_if<VlContainsCustomStruct<T>::value, void>::type
    write_var(VlUnpacked<T, N_Depth>& var, int /*width*/, const char* name, int dimension,
              std::uint32_t randmodeIdx = std::numeric_limits<std::uint32_t>::max()) {
        clear_struct_arr(name);
        record_struct_arr(var, name, dimension, {}, {}, randmodeIdx);
    }

    // Register associative array of non-struct types
    template <typename T_Key, typename T_Value, typename T_KeyLess>
    typename std::enable_if<!VlContainsCustomStruct<T_Value>::value, void>::type
    write_var(VlAssocArray<T_Key, T_Value, T_KeyLess>& var, int width, const char* name,
              int dimension,
              std::uint32_t randmodeIdx = std::numeric_limits<std::uint32_t>::max()) {
        if (registeredThisCall(name, &var)) return;
        if (!isRegistered(name, var)) {
            std::vector<size_t> keyWidths;
            VlRandomAssocKeyWidths<VlAssocArray<T_Key, T_Value, T_KeyLess>>::push(keyWidths);
            m_vars[name] = std::make_shared<
                const VlRandomArrayVarTemplate<VlAssocArray<T_Key, T_Value, T_KeyLess>>>(
                name, width, &var, dimension, randmodeIdx, keyWidths);
            if (dimension == 1
                && (std::is_integral<T_Value>::value || VlIsVlWide<T_Value>::value)) {
                m_pinnedArrays.insert(name);
            }
        }
        if (dimension > 0) {
            m_index = 0;
            clear_arr_table(name);
            record_arr_table(var, name, dimension, {}, {});
        }
    }

    // Register associative array of structs
    template <typename T_Key, typename T_Value, typename T_KeyLess>
    typename std::enable_if<VlContainsCustomStruct<T_Value>::value, void>::type
    write_var(VlAssocArray<T_Key, T_Value, T_KeyLess>& var, int /*width*/, const char* name,
              int dimension,
              std::uint32_t randmodeIdx = std::numeric_limits<std::uint32_t>::max()) {
        if (registeredThisCall(name, &var)) return;
        clear_struct_arr(name);
        record_struct_arr(var, name, dimension, {}, {}, randmodeIdx);
    }

    // ---  Record Arrays: flat and struct  ---

    // Record a flat (non-class) element into the array variable table
    template <typename T>
    typename std::enable_if<!std::is_class<T>::value || VlIsVlWide<T>::value, void>::type
    record_arr_table(T& var, const std::string& name, int /*dimension*/,
                     std::vector<IData> indices, std::vector<size_t> idxWidths) {
        m_arr_vars[generateKey(name, m_index)]
            = std::make_shared<ArrayInfo>(name, &var, m_index, indices, idxWidths);
        ++m_index;
#ifdef VL_DEBUG
        ++s_arrayElemsRecorded;
#endif
    }

    template <typename T>
    typename std::enable_if<!std::is_class<T>::value || VlIsVlWide<T>::value, void>::type
    update_arr_table(T& var, const std::string& name, int /*dimension*/) {
        const auto it = m_arr_vars.find(generateKey(name, m_index++));
        assert(it != m_arr_vars.end());
        const ArrayInfo& arrayInfo = *it->second;
        it->second = std::make_shared<const ArrayInfo>(arrayInfo.m_name, &var, arrayInfo.m_index,
                                                       arrayInfo.m_indices, arrayInfo.m_idxWidths);
    }

    // This is the "Sender" API for the generated code.
    // The elements to make distinct are taken from the array element table at
    // solve time, so a container resized by the solver is handled correctly.
    void rand_unique(const std::string& name, const uint32_t key) {
        m_uniqueArrays[key].insert(name);
    }
    // Define, in each solve, '__Vrd_<name>' reading associative array 'var' named 'name', of
    // elements of 'valueWidth' bits, by a key of 'keyWidth' bits, see emitKeySets(). Each solve
    // first records its current elements, which may differ from those it was registered with.
    template <typename T_Key, typename T_Value, typename T_KeyLess>
    void key_set(VlAssocArray<T_Key, T_Value, T_KeyLess>& var, const std::string& name,
                 int keyWidth, int valueWidth) {
        VlAssocArray<T_Key, T_Value, T_KeyLess>* const varp = &var;
        m_keySets[name] = KeySet{keyWidth, valueWidth, [varp, name](VlRandomizerState& state) {
                                     state.m_index = 0;
                                     state.clear_arr_table(name);
                                     state.record_arr_table(*varp, name, 1, {}, {});
                                 }};
        // Now too, as a copy updating the array's registration reads the elements it has
        m_keySets[name].record(*this);
    }
    // Start the values a hard constraint, registered next, allows every element of an array
    void unique_domain(const std::string& name, uint32_t width, bool isSigned) {
        m_uniqueDomains[name].push_back(UniqueDomain{m_constraints.size(), width, isSigned, {}});
        m_uniqueDomainName = name;
    }
    // Add values lo to hi, keys ordered from the least signed value, to the values started
    void unique_range(uint64_t lo, uint64_t hi) {
        m_uniqueDomains[m_uniqueDomainName].back().ranges.emplace_back(lo, hi);
    }

    // Recursively record all elements in an unpacked array
    template <typename T, std::size_t N_Depth>
    void record_arr_table(VlUnpacked<T, N_Depth>& var, const std::string& name, int dimension,
                          std::vector<IData> indices, std::vector<size_t> idxWidths) {
        if ((dimension > 0) && (N_Depth != 0)) {
            idxWidths.push_back(32);
            for (size_t i = 0; i < N_Depth; ++i) {
                const std::string indexed_name = name + "[" + std::to_string(i) + "]";
                indices.push_back(i);
                record_arr_table(var.operator[](i), indexed_name, dimension - 1, indices,
                                 idxWidths);
                indices.pop_back();
            }
        }
    }

    // Recursively update pointers to all elements in an unpacked array
    template <typename T, std::size_t N_Depth>
    void update_arr_table(VlUnpacked<T, N_Depth>& var, const std::string& name, int dimension) {
        assert(dimension > 0);
        for (size_t i = 0; i < N_Depth; ++i) {
            update_arr_table(var[i], name + "[" + std::to_string(i) + "]", dimension - 1);
        }
    }

    // Recursively record all elements in a queue
    template <typename T, size_t N_MaxSize>
    void record_arr_table(VlQueue<T, N_MaxSize>& var, const std::string& name, int dimension,
                          std::vector<IData> indices, std::vector<size_t> idxWidths) {
        if ((dimension > 0) && (var.size() != 0)) {
            idxWidths.push_back(32);
            for (size_t i = 0; i < var.size(); ++i) {
                const std::string indexed_name = name + "[" + std::to_string(i) + "]";
                indices.push_back(i);
                record_arr_table(var.atWrite(i), indexed_name, dimension - 1, indices, idxWidths);
                indices.pop_back();
            }
        }
    }

    // Recursively update pointers to all elements in a queue
    template <typename T, size_t N_MaxSize>
    void update_arr_table(VlQueue<T, N_MaxSize>& var, const std::string& name, int dimension) {
        assert(dimension > 0);
        for (size_t i = 0; i < var.size(); ++i) {
            update_arr_table(var.atWrite(i), name + "[" + std::to_string(i) + "]", dimension - 1);
        }
    }

    // Recursively record all elements in an associative array
    template <typename T_Key, typename T_Value, typename T_KeyLess>
    void record_arr_table(VlAssocArray<T_Key, T_Value, T_KeyLess>& var, const std::string& name,
                          int dimension, std::vector<IData> indices,
                          std::vector<size_t> idxWidths) {
        if ((dimension > 0) && (var.size() != 0)) {
            for (auto it = var.begin(); it != var.end(); ++it) {
                const T_Key& key = it->first;
                const T_Value& value = it->second;

                std::string indexed_name;
                std::vector<size_t> integral_index;
                size_t idx_width = 0;

                process_key(key, indexed_name, integral_index, name, idx_width);

                // Update indices and widths
                idxWidths.push_back(idx_width);
                indices.insert(indices.end(), integral_index.begin(), integral_index.end());

                record_arr_table(var.atWrite(key), indexed_name, dimension - 1, indices,
                                 idxWidths);

                // Cleanup indices and widths
                idxWidths.pop_back();
                indices.resize(indices.size() - integral_index.size());
            }
        }
    }

    // Recursively update pointers to all elements in an associative array
    template <typename T_Key, typename T_Value, typename T_KeyLess>
    void update_arr_table(VlAssocArray<T_Key, T_Value, T_KeyLess>& var, const std::string& name,
                          int dimension) {
        assert(dimension > 0);
        for (auto it = var.begin(); it != var.end(); ++it) {
            const T_Key& key = it->first;
            std::string indexed_name;
            std::vector<size_t> integral_index;
            size_t idx_width = 0;
            process_key(key, indexed_name, integral_index, name, idx_width);
            update_arr_table(var.atWrite(key), indexed_name, dimension - 1);
        }
    }

    // Register a single structArray element via write_var
    template <typename T>
    typename std::enable_if<VlContainsCustomStruct<T>::value, void>::type
    record_struct_arr(T& var, const std::string& name, int /*dimension*/,
                      const std::vector<IData>& indices, const std::vector<size_t>& idxWidths,
                      std::uint32_t randmodeIdx) {
        write_var(var, 1ULL, structElementName(name, indices, idxWidths), 1ULL, randmodeIdx);
    }

    template <typename T>
    typename std::enable_if<VlContainsCustomStruct<T>::value, void>::type
    update_struct_arr(T& var, const std::string& name) {
        update_var(var, name.c_str());
    }

    // Recursively process VlUnpacked of structs
    template <typename T, std::size_t N_Depth>
    void record_struct_arr(VlUnpacked<T, N_Depth>& var, const std::string& name, int dimension,
                           std::vector<IData> indices, std::vector<size_t> idxWidths,
                           std::uint32_t randmodeIdx) {
        if (dimension > 0 && N_Depth != 0) {
            constexpr size_t idx_width = 1 << VL_CLOG2_CE_Q(VL_CLOG2_CE_Q(N_Depth) + 1);
            idxWidths.push_back(idx_width);
            for (size_t i = 0; i < N_Depth; ++i) {
                indices.push_back(i);
                record_struct_arr(var.operator[](i), name, dimension - 1, indices, idxWidths,
                                  randmodeIdx);
                indices.pop_back();
            }
        }
    }

    template <typename T, std::size_t N_Depth>
    void update_struct_arr(VlUnpacked<T, N_Depth>& var, const std::string& name) {
        constexpr size_t idx_width = 1 << VL_CLOG2_CE_Q(VL_CLOG2_CE_Q(N_Depth) + 1);
        for (size_t i = 0; i < N_Depth; ++i) {
            std::ostringstream oss;
            oss << name << "." << std::hex << std::setw(int(idx_width / 4)) << std::setfill('0')
                << static_cast<int>(i);
            update_struct_arr(var[i], oss.str());
        }
    }

    // Recursively process VlQueue of structs
    template <typename T, size_t N_MaxSize>
    void record_struct_arr(VlQueue<T, N_MaxSize>& var, const std::string& name, int dimension,
                           std::vector<IData> indices, std::vector<size_t> idxWidths,
                           std::uint32_t randmodeIdx) {
        if ((dimension > 0) && (var.size() != 0)) {
            idxWidths.push_back(32);
            for (size_t i = 0; i < var.size(); ++i) {
                indices.push_back(i);
                record_struct_arr(var.atWrite(i), name, dimension - 1, indices, idxWidths,
                                  randmodeIdx);
                indices.pop_back();
            }
        }
    }

    template <typename T, size_t N_MaxSize>
    void update_struct_arr(VlQueue<T, N_MaxSize>& var, const std::string& name) {
        for (size_t i = 0; i < var.size(); ++i) {
            std::ostringstream oss;
            oss << name << "." << std::hex << std::setw(8) << std::setfill('0')
                << static_cast<int>(i);
            update_struct_arr(var.atWrite(i), oss.str());
        }
    }

    // Recursively process associative arrays of structs
    template <typename T_Key, typename T_Value, typename T_KeyLess>
    void record_struct_arr(VlAssocArray<T_Key, T_Value, T_KeyLess>& var, const std::string& name,
                           int dimension, const std::vector<IData>& indices,
                           const std::vector<size_t>& idxWidths, std::uint32_t randmodeIdx) {
        if ((dimension > 0) && (!var.empty())) {
            for (auto it = var.begin(); it != var.end(); ++it) {
                const T_Key& key = it->first;
                const T_Value& value = it->second;

                std::string indexed_name;
                std::vector<size_t> integral_index;
                size_t idx_width = 0;

                process_key(key, indexed_name, integral_index, name, idx_width);
                const std::string result = assocStructKeySuffix(integral_index, idx_width);
                // After the indices of the dimensions outside, as named by the constraints
                record_struct_arr(var.atWrite(key),
                                  structElementName(name, indices, idxWidths) + "." + result,
                                  dimension - 1, {}, {}, randmodeIdx);
            }
        }
    }

    template <typename T_Key, typename T_Value, typename T_KeyLess>
    void update_struct_arr(VlAssocArray<T_Key, T_Value, T_KeyLess>& var, const std::string& name) {
        for (auto it = var.begin(); it != var.end(); ++it) {
            const T_Key& key = it->first;

            std::string indexed_name;
            std::vector<size_t> integral_index;
            size_t idx_width = 0;

            process_key(key, indexed_name, integral_index, name, idx_width);
            const std::string result = assocStructKeySuffix(integral_index, idx_width);
            update_struct_arr(var.atWrite(key), name + "." + result);
        }
    }

    // ---  Helper functions  ---

    // Helper: Register all members of a user-defined struct
    template <typename T, std::size_t... I>
    void modifyMembers(T& obj, std::index_sequence<I...>, const std::string& baseName,
                       std::uint32_t randmodeIdx) {
        // Use the indices to access each member via std::get
        const std::vector<std::string> names = obj.memberNames();
        const std::vector<const char*> domains = obj.memberEnumDomains();
        // A randc member cycles in each instance of the struct (IEEE 1800-2023 18.4.2)
        const std::vector<int> randcs = obj.memberRandc();
        const std::vector<int> ids = obj.memberSolverIds();
        (void)std::initializer_list<int>{
            (write_var(std::get<I>(obj.getMembers(obj)), obj.memberWidth()[I],
                       (baseName + "." + names[I]).c_str(), obj.memberDimension()[I], randmodeIdx),
             domains[I] ? enum_domain(baseName + "." + names[I], domains[I]) : void(),
             randcs[I] ? markRandc(baseName + "." + names[I]) : void(),
             ids[I] ? nonRandMember(baseName + "." + names[I], ids[I]) : void(), 0)...};
    }

    template <typename T, std::size_t... I>
    void updateMembers(T& obj, std::index_sequence<I...>, const std::string& baseName) {
        (void)std::initializer_list<int>{
            (update_var(std::get<I>(obj.getMembers(obj)),
                        (baseName + "." + obj.memberNames()[I]).c_str()),
             0)...};
    }

    template <typename T>
    typename std::enable_if<!VlContainsCustomStruct<T>::value && !IsVlUnpacked<T>::value,
                            void>::type
    update_var(T& var, const char* name) {
        auto it = m_vars.find(name);
        assert(it != m_vars.end());
        it->second = std::make_shared<const VlRandomVar>(
            name, it->second->width(), &var, it->second->dimension(), it->second->randModeIdx());
    }

    template <typename T>
    typename std::enable_if<VlIsCustomStruct<T>::value, void>::type update_var(T& var,
                                                                               const char* name) {
        updateMembers(var, var.memberIndices(), name);
    }

    template <typename T, size_t N_MaxSize>
    typename std::enable_if<!VlContainsCustomStruct<T>::value, void>::type
    update_var(VlQueue<T, N_MaxSize>& var, const char* name) {
        auto it = m_vars.find(name);
        assert(it != m_vars.end());
        const int dimension = it->second->dimension();
        it->second = std::make_shared<const VlRandomArrayVarTemplate<VlQueue<T, N_MaxSize>>>(
            name, it->second->width(), &var, dimension, it->second->randModeIdx());
        m_index = 0;
        update_arr_table(var, name, dimension);
    }

    template <typename T, size_t N_MaxSize>
    typename std::enable_if<VlContainsCustomStruct<T>::value, void>::type
    update_var(VlQueue<T, N_MaxSize>& var, const char* name) {
        update_struct_arr(var, name);
    }

    template <typename T, std::size_t N_Depth>
    typename std::enable_if<!VlContainsCustomStruct<T>::value, void>::type
    update_var(VlUnpacked<T, N_Depth>& var, const char* name) {
        const auto it = m_vars.find(name);
        std::shared_ptr<const VlRandomVar>* const regp
            = it != m_vars.end() ? &it->second : nativeHiddenp(name);
        assert(regp);
        const int dimension = (*regp)->dimension();
        *regp = std::make_shared<const VlRandomArrayVarTemplate<VlUnpacked<T, N_Depth>>>(
            name, (*regp)->width(), &var, dimension, (*regp)->randModeIdx());
        m_index = 0;
        update_arr_table(var, name, dimension);
    }

    template <typename T, std::size_t N_Depth>
    typename std::enable_if<VlContainsCustomStruct<T>::value, void>::type
    update_var(VlUnpacked<T, N_Depth>& var, const char* name) {
        update_struct_arr(var, name);
    }

    template <typename T_Key, typename T_Value, typename T_KeyLess>
    typename std::enable_if<!VlContainsCustomStruct<T_Value>::value, void>::type
    update_var(VlAssocArray<T_Key, T_Value, T_KeyLess>& var, const char* name) {
        auto it = m_vars.find(name);
        assert(it != m_vars.end());
        const int dimension = it->second->dimension();
        std::vector<size_t> keyWidths;
        VlRandomAssocKeyWidths<VlAssocArray<T_Key, T_Value, T_KeyLess>>::push(keyWidths);
        it->second = std::make_shared<
            const VlRandomArrayVarTemplate<VlAssocArray<T_Key, T_Value, T_KeyLess>>>(
            name, it->second->width(), &var, dimension, it->second->randModeIdx(), keyWidths);
        m_index = 0;
        update_arr_table(var, name, dimension);
    }

    template <typename T_Key, typename T_Value, typename T_KeyLess>
    typename std::enable_if<VlContainsCustomStruct<T_Value>::value, void>::type
    update_var(VlAssocArray<T_Key, T_Value, T_KeyLess>& var, const char* name) {
        update_struct_arr(var, name);
    }

    // Helper: Generate unique variable key from name and index
    static std::pair<std::string, int> generateKey(const std::string& name, int idx) {
        if (!name.empty() && name[0] == '\\') {
            const size_t space_pos = name.find(' ');
            return {space_pos != std::string::npos ? name.substr(0, space_pos) : name, idx};
        }
        const size_t bracket_pos = name.find('[');
        return {bracket_pos != std::string::npos ? name.substr(0, bracket_pos) : name, idx};
    }

    // Helper: Clear existing array element entries for a base name
    void clear_arr_table(const std::string& name) {
        for (int index = 0;; ++index) {
            const auto it = m_arr_vars.find(generateKey(name, index));
            if (it == m_arr_vars.end()) break;
            m_arr_vars.erase(it);
        }
        // The elements registered next are counted again, see countMatchingElements, and their
        // texts built again, see elementTerm
        const auto it = m_vars.find(name);
        if (it != m_vars.end()) {
            it->second->clearCounts();
            it->second->clearTerms();
        }
    }

    // Name a new solver constant for the constraints, as the element index of an array
    // 'inside'. It is not a variable: never sampled, pinned or read back.
    std::string fresh_const();
    // Name, for a constraint, the read of 'var', of 'width' bits, now of the value 'value',
    // through a non-rand class handle: the variable of the same storage the solve randomizes,
    // registered by this randomizer or by an object merged into it (see merge_nested), unless
    // its rand_mode is off; else the value (IEEE 1800-2023 18.4, 18.5.8)
    /// The object of handle objh is in the random set of this randomize(): the object
    /// randomized, or one its solve solves, so its variables are this solve's (IEEE 1800-2023
    /// 18.5.8)
    template <typename T_Class>
    void random_object(const VlClassRef<T_Class>& objh) {
        m_randomObjps.insert(dynamic_cast<const void*>(objh.operator->()));
    }
    /// The object of handle objh, of a rand class handle, is randomized by its own randomize(),
    /// as its class cannot be merged into this solve, so its members read through non-rand
    /// class handles stay their values, warned of (see alias_random)
    template <typename T_Class>
    void own_object(const VlClassRef<T_Class>& objh) {
        m_ownObjps.insert(dynamic_cast<const void*>(objh.operator->()));
    }
    /// Name, for a constraint, the read of var, a member of width bits of the object of handle
    /// objh, now of the value 'value', through a non-rand class handle, resolved once the
    /// solve is set up (see resolveObjectReads): the variable the solve has for its storage,
    /// unless its rand_mode is off, whatever handle names it (IEEE 1800-2023 18.5.8); else, its
    /// object being in the random set and the member active, a variable of its own, of the
    /// values of the enum domain if not nullptr; else the value. readName names the read, at
    /// filename:linenum, of a randc member if randc, for a warning where it stays its value.
    template <typename T_Class, typename T>
    std::string candidate(const VlClassRef<T_Class>& objh, T& var, int width,
                          const std::string& value, bool active, const char* domain,
                          const char* readName, bool randc, const char* filename,
                          uint32_t linenum) {
        const void* const objp = dynamic_cast<const void*>(objh.operator->());
        std::string name = addCandidate(&var, width, value);
        Candidate& candr = m_candidates.back();
        candr.objp = objp;
        candr.active = active;
        candr.domain = domain;
        candr.readName = readName;
        candr.randc = randc;
        candr.filename = filename;
        candr.linenum = linenum;
        return name;
    }
    /// Whether candidate() of the object of handle objh, of a member active or not, may read
    /// a variable of this solve: its object is in the random set as recorded so far; or if own
    /// whether its object is randomized by its own randomize() (see own_object)
    template <typename T_Class>
    bool alias_random(const VlClassRef<T_Class>& objh, bool active, bool own) const {
        return active && inRandomSet(dynamic_cast<const void*>(objh.operator->()), own);
    }
    /// Make this randomize() fail without solving, for the reason 'msg' at filename:linenum,
    /// unless a reason is recorded already. 'warned' if the reason was reported already.
    void fail_pending(const std::string& msg, const char* filename, uint32_t linenum,
                      bool warned = false);
    /// Whether this randomize() fails for a reason fail_pending() recorded
    bool failed() const { return !m_failPending.empty(); }
    /// Warn of 'msg', a constraint this randomize() ignores, once for filename:linenum
    void warn_ignored(const std::string& msg, const char* filename, uint32_t linenum);
    /// Warn (UNSATCONSTR), once for filename:linenum, that the read 'what' through a non-rand
    /// class handle, of a member of an object this randomize() randomizes, is its value before
    /// the call, as not read by its object for the reason 'why'
    void state_constr(const std::string& what, const char* filename, uint32_t linenum,
                      const char* why);
    /// Whether randomize() may give the array 'name' the 'size' elements its constraints
    /// solved for, see VerilatedContext::randArrayMax. If not, makes this randomize() fail,
    /// warning, unless it has already failed, of the array and of the constraint sizing it at
    /// filename:linenum.
    bool array_size_ok(IData size, const char* name, const char* filename, uint32_t linenum);
    // varNames are the solver variables the constraint names, kept without copying until
    // clearConstraints(), so they must live that long (the generated code passes literals)
    // column is that of the constraint item, its copies, as for the elements of a foreach,
    // reported unsatisfied once, or 0 for a constraint no item states
    void hard(std::string constraint, std::initializer_list<const char*> varNames = {},
              const char* filename = "", uint32_t linenum = 0, const char* source = "",
              uint32_t column = 0);
    // varNames are the solver variables a disable_soft() removes the constraint by
    void soft(std::string constraint, std::initializer_list<std::string> varNames,
              const char* filename = "", uint32_t linenum = 0, const char* source = "",
              uint32_t column = 0);
    // A soft constraint picking a value of a dist, of lower priority than every other soft
    // constraint, as a dist's weights constrain nothing (IEEE 1800-2023 18.5.13)
    void soft_dist(std::string constraint, std::initializer_list<std::string> varNames,
                   const char* filename = "", uint32_t linenum = 0, const char* source = "",
                   uint32_t column = 0);
    // name is kept without copying until clearConstraints(), like hard()'s varNames, so it
    // must live that long (the generated code passes literals)
    // A hard constraint of this solve holds random scalar 'var' below 2^bits, so it is declared
    // with as many bits, zero-extended to its width (see emitDeclares): the solver then works
    // on that many, which is all the values it can take
    template <typename T>
    void upper_bound(T& var, int bits) {
        upperBound(&var, bits);
    }
    void pin_var(const char* name, int width, uint64_t value) {
        std::string constraint = "(__Vbv (= "s + name + " (_ bv" + std::to_string(value) + " "
                                 + std::to_string(width) + ")))";
        hard(std::move(constraint), {name});
    }
    void disable_soft(const std::string& varName);
    // A disable_soft() under a guard reading random variables, keep the SMT text of a constraint
    // that holds where the guard does not: the soft constraints the variable directly appears
    // in, registered before, are dropped only in a solution where the guard holds, the guard
    // being decided as without the directive (IEEE 1800-2023 18.5.13.2, see nextGuarded)
    void disable_soft_guarded(const std::string& varName, const std::string& keep);

    // Register a dist, of the next constraint added, whose value is drawn by weight against
    // the solver (see solveDist): of solver term 'target' and 'width' bits, its items weighed
    // as a whole if 'rangeMass', else each value. Its buckets follow, see dist_bucket().
    void dist_add(bool isSoft, std::string target, const char* filename, uint32_t linenum,
                  int width, bool rangeMass, uint32_t column);
    // Add a bucket of the last dist: its mass, by which it is drawn, and its values, the
    // count of each piece from its first value, a second piece of none if it has one
    template <typename T_Mass, typename T_First0, typename T_Count0, typename T_First1,
              typename T_Count1>
    void dist_bucket(const T_Mass& mass, const T_First0& first0, const T_Count0& count0,
                     const T_First1& first1, const T_Count1& count1) {
        DistBucket bucket;
        distWords(mass, bucket.mass);
        distAddPiece(bucket, first0, count0);
        distAddPiece(bucket, first1, count1);
        // A runtime weight of zero, or a bucket of no value, is never drawn
        if (!VL_MOSTSETBITP1_W(bucket.mass.size(), WDataInP::external(bucket.mass.data()))
            || bucket.pieces.empty()) {
            return;
        }
        m_dists.back().buckets.push_back(std::move(bucket));
    }
    // Start a 'randomize() with' call of site 'site' through a handle of a class that classes
    // sizing arrays extend, which the object's own randomize() solves, its constraint setups
    // running the call's setup (IEEE 1800-2023 18.5.2, 18.7)
    void inline_begin(IData site) {
        s_inlineCalls.push_back(InlineCall{this, site, {}, {}, {}, {}, {}, 0, 0, false});
    }
    // Capture a value of the call, which lives until release_inline()
    template <typename T>
    void inline_capture(const T& value) {
        s_inlineCalls.back().captures.push_back(&value);
    }
    // The call's site, or 0 outside of one
    IData inline_site() {
        const InlineCall* const callp = inlineCallp();
        return callp ? callp->site : 0;
    }
    // The methods below up to inline_sized() are called only from the call's setup branch,
    // which runs only when inline_site() names a call of this state: inlineCallp() is set
    // The call's captured value 'index', for its setup
    template <typename T>
    void inline_load(IData index, T& valuer) {
        valuer = *static_cast<const T*>(inlineCallp()->captures[index]);
    }
    // Around the call's setup, so the variables its constraints name, and those only it
    // registers, are known
    void inline_vars_begin();
    void inline_vars_end();
    // The object's randomization solved the sizes and resized its arrays, but has no solve
    // after it, so it runs again for the call to resize its arrays and solve with them
    void inline_resize() { s_inlineCalls.back().resized = true; }
    // Whether the sizes are solved, so the call's setup resizes its arrays and pins their sizes
    bool inline_sized() {
        const InlineCall* const callp = inlineCallp();
        return callp->solves > 0 || callp->resized;
    }
    // Pin size variable 'name' of an array the call's constraints read, if registered
    void inline_pin(const char* name, int width, uint64_t value) {
        if (m_vars.count(name)) pin_var(name, width, value);
    }
    // End the call; if ok, it succeeded, so the variables its constraints name get their
    // solution back, as the object's randomization randomizes variables its own constraints do
    // not solve after its solve. Those only the call registers are unregistered.
    void release_inline(bool ok);

    // Add a hard constraint that applies only while variable varName is registered
    void pin_frozen(const std::string& varName, std::string&& constraint) {
        m_frozenPins.emplace_back(varName, std::move(constraint));
        m_pendingTablesHash = 0;
    }
    // Keep at its value, as pin_frozen(), each variable registered by now whose name extends
    // prefix, but the object's own scalars the compiler pins: its arrays, and the scalars and
    // arrays of the objects the object named prefix holds (IEEE 1800-2023 18.8)
    void pin_frozen_prefix(const std::string& prefix);
    // Record that smtName, named name in the source, is a member of a null handle, which a
    // constraint added after reads in an evaluation error that fails the next solve (IEEE
    // 1800-2023 18.5.12), unless a guard keeps it out. Return smtName, standing in for it.
    std::string null_read(const std::string& name, const std::string& smtName);
    // What a table's values need of the solver, which the compiler finds in their text, as
    // solverLogic() reads it in a constraint's: an array constant, or another array term or a
    // product or quotient of variables
    enum TableNeeds : uint8_t { TABLE_CONST_ARRAY = 1, TABLE_ARRAY_TERMS = 2 };
    // Build an SMT function of the indexWidth-bit '?i' to valueWidth bits: the value of each
    // key, then the value of other keys, which table_end() returns the name of. It is defined in
    // every solver session until clearConstraints(), once for every equal one.
    void table_begin(int indexWidth, int valueWidth, bool positional, uint8_t needs);
    void table_entry(const std::string& key, std::string value);
    std::string table_end(const std::string& otherwise);
    // Name the 'width'-bit term 'text', which needs what 'needs' says, as a table of no
    // parameter, so a term many constraints repeat is written once
    std::string table_term(int width, uint8_t needs, const std::string& text) {
        m_tableBuilders.push_back(
            TableBuilder{"() (_ BitVec " + std::to_string(width) + ") ", 0, false, needs, {}, {}});
        return table_end(text);
    }
    // Set up the constraints of an object to be merged into 'into' at 'path' (see
    // merge_nested): its tables named apart from those of the others merged into the same
    // randomizer, and the objects it holds merged, until clearConstraints(), into that
    // randomizer rather than into this, so each object of a solve is merged once. A keyed
    // merge, of an object whose objects may reach objects of its class, names the objects
    // merged on the way from it by keys in reach order under its path, as such a merge may be
    // as deep as the objects are many
    void nested_into(VlRandomizerState& into, const std::string& path, bool keyed = false);
    void clearConstraints();
#ifdef VL_DEBUG
    // For tests: elements of arrays recorded by all states
    static uint64_t arrayElemsRecorded() { return s_arrayElemsRecorded; }
#endif
    // The term of element 'index' of scalar array 'name' in a constraint: the element's
    // constant, or, for an index the array has no element at, a constant of its own
    const std::string& elemTerm(const std::string& name, IData index);
    // The term of the element of multi-dimensional scalar array 'name' at an index of each
    // dimension, outermost first
    template <typename... T_Indices>
    const std::string& elemTerm(const std::string& name, IData index0, IData index1,
                                T_Indices... indices) {
        return elemTermAt(name, {index0, index1, static_cast<IData>(indices)...});
    }
    // The term of an element of array name not registered, at indices (see elemTerm)
    const std::string& unregisteredTerm(const std::string& name,
                                        const std::vector<IData>& indices);
    const std::string& elemTermAt(const std::string& name, const std::vector<IData>& indices);
    // The term of the element of scalar array 'name' at index term 'index' the solver gives
    const std::string& elemChain(const std::string& name, const std::string& index);
    // Declare array 'name' element by element, see elemTerm
    void markScalar(const std::string& name) {
        const auto it = m_vars.find(name);
        if (it != m_vars.end()) it->second->scalar(true);
    }
    // The variable a term of a solver reply names: of an element of a scalar array, or the
    // array of a (select ...), whose indices are appended, or the term itself
    std::string termVarName(const std::string& term, std::vector<std::string>& indices) const;
    // The registered variables a dist's solver term names, each once per naming
    std::vector<std::string> distVarNames(const std::string& target) const;
    void clearAll();  // Clear both constraints and variables
    // Have the next clearConstraints() unregister the fields of the objects in a class handle
    // array, registered after this: returns whether this is the first since clearConstraints()
    bool clear_elem_vars(const std::string& arrayName);
    // Unregister a variable
    void clear_var(const std::string& name) { m_vars.erase(name); }
    // Function argument variable solved in a round, as V3SolverSmt lists it; the names are
    // string literals
    struct FuncArgRoundSpec final {
        const char* name;  // Solver name of the variable
        int round;  // Solve round that solves it
        // Name of its size variable if it is an array of a size the solve chooses, else ""
        const char* sizeName;
    };
    // Start solving in rounds, fixing each function argument variable after its round
    void func_round_start(int lastRound, std::initializer_list<FuncArgRoundSpec> argRounds);
    // Fix the values solved by solvedr, and advance to the next round; false after the last
    bool func_round_next(const VlRandomizerState& solvedr);
    // Whether the final round is being solved
    bool func_round_final() const { return !funcPreRound(); }
    // Stop solving in rounds; if they failed, set the values they changed back through the
    // variables solvedr, which solved the final round, registered
    void func_round_end(bool ok, const VlRandomizerState& solvedr);
    // Whether the function argument variables are solved, so the call can be evaluated
    bool func_args_ready(std::initializer_list<const char*> names) const;
    void markRandc(const std::string& name);  // Mark variable as randc for cyclic tracking
    void markRandcStatic(const std::string& name);  // Mark a static randc variable
    void markSizeVar(const std::string& name) { m_sizeVars.insert(name); }  // Of array size
    // Register bits lsb to lsb + width - 1 of variable 'name' as read by no constraint, which
    // the compiler found (V3SolverSmt SolverFreeBitsVisitor)
    void freeBits(const std::string& name, int lsb, int width) {
        std::vector<std::pair<int, int>>& ranges = m_freeBits[name];
        const std::pair<int, int> range{lsb, width};
        if (std::find(ranges.begin(), ranges.end(), range) == ranges.end()) {
            ranges.push_back(range);
        }
    }
    // Mark 'name' as the size variable of an array this randomize() resizes
    void markResized(const std::string& name) { m_resized.insert(name); }
    // Of an array whose element reads by a random index name it only while it is solved
    void markHeldLookup(const std::string& name) { m_heldLookups.insert(name); }
    /// Exclude the sizes the size variables hold from the next size solves of this call, as
    /// the solve of the elements failed with them. Returns true.
    bool exclude_sizes();
    /// Stop excluding sizes, as the call ends. Returns true.
    // Add the size assignment this randomizer excluded last to 'to', which the setup of the
    // next try of randomize() with copies this randomizer from. Returns true.
    bool carry_size_exclusions(VlRandomizerState& to) {
        if (!m_sizeExclusions.empty()) to.m_sizeExclusions.push_back(m_sizeExclusions.back());
        return true;
    }
    bool clear_size_exclusions() {
        m_sizeExclusions.clear();
        return true;
    }
    /// Whether an unsatisfied solve is reported, as it is not when the call tries other sizes
    /// after it. Returns true.
    bool quiet_unsat(bool flag) {
        m_quietUnsat = flag;
        return true;
    }
    /// Whether, until called with false, the constraints set up keep as hard constraints the
    /// soft constraints the last solve before the first call with true kept, so that a solve
    /// they then do not fit fails rather than drops them. Only for the same setup made again,
    /// as a randomize() bounding sizes does: the same constraints registered in the same order,
    /// in this randomizer, or one assigned again from the randomizer it was a copy of (see
    /// VlRandomizer::operator=). The randomizer copied from is known by its address, so it must
    /// not be assigned, moved or freed meanwhile; one that had no state when first copied from
    /// is not known, so the hold is not carried from it. Returns true.
    bool hold_softs(bool flag);
    // As this state, of a copy of randomizer sourcep, replaces fromp: take the soft constraints
    // fromp holds, if any, as of the same setup made again, if it was of a copy of it too
    void takeSoftHold(VlRandomizerState* fromp, const void* sourcep) {
        m_softHold.sourcep = sourcep;
        if (!fromp || !fromp->m_softHold.on || fromp->m_softHold.sourcep != sourcep) return;
        m_softHold.held.swap(fromp->m_softHold.held);
        m_softHold.count = fromp->m_softHold.count;
        m_softHold.on = true;
    }
    // As this state, of a copy of randomizer sourcep, replaces fromp: take the values a solve of
    // sizes of fromp chose for the final solve, if fromp was of a copy of it too
    void takeSizeLayerValues(VlRandomizerState* fromp, const void* sourcep) {
        m_sizeLayerValues.clear();
        if (fromp && fromp->m_softHold.sourcep == sourcep) {
            m_sizeLayerValues.swap(fromp->m_sizeLayerValues);
            m_sizeLayerCall = fromp->m_sizeLayerCall;
        }
    }
    // As a copy, which no solve of sizes of this call made
    void clearSizeLayerValues() { m_sizeLayerValues.clear(); }
    /// Report why the constraints set up now, with the sizes excluded, are unsatisfied, as an
    /// unsatisfied solve does when not quiet. Returns true.
    bool report_unsat();
    /// Report why a call failed for another reason after tries of other sizes, whose
    /// unsatisfied constraints were not reported: the constraints set up now if they are
    /// unsatisfied, else that it failed. Returns true.
    bool report_retry_failure();
    /// Whether the last solve failed as its constraints are unsatisfied, not for another
    /// reason, as reading a member of a null handle
    bool unsat() const { return m_unsat; }
    /// Restrict variable name to its enum values: domain is a Bool term over '__Ve'
    void enum_domain(const std::string& name, const char* domain) { m_enumDomains[name] = domain; }
    /// Add to the values of the enum of variable name's elements those from lo to hi, a run
    /// above those added before; the runs of a registration repeated on a later call are held
    void enum_range(const std::string& name, IData lo, IData hi) {
        FastRanges& rangesr = m_enumRanges[name];
        if (rangesr.empty() || rangesr.back().hi < lo) rangesr.push_back({lo, hi, 1, 1});
    }
    /// Register solve-before ordering of bits [lsb, lsb + width) of variables or array
    /// elements, all bits if width is 0
    void solveBefore(const std::string& beforeName, IData beforeLsb, IData beforeWidth,
                     const std::string& afterName, IData afterLsb, IData afterWidth);
    void set_randmode(const VlQueue<CData>& randmode) { m_randmodep = &randmode; }
    // The solver variables and constraints of the object a rand class handle holds, of the
    // object's class (IEEE 1800-2023 18.5.2), set up in 'from', are solved with this
    // randomizer's. A variable named by 'path', the handle's path, prefixed to its name in
    // 'from', unless already registered here, as by a constraint of this randomizer's class.
    // A variable keeps its enum domain, and one of 'from' with rand_mode off is disabled here.
    void merge_nested(const VlRandomizerState& from, const std::string& path);
    // Remove what merge_nested() added for 'path', as its handle may hold another object
    void clear_nested(const std::string& path);
    // Whether this randomizer's object was merged already into the randomizer all objects
    // merged into 'into' merge into, since its clearConstraints() (see nested_into), so an
    // object several handles or paths reach is merged once (IEEE 1800-2023 18.5.2)
    bool nested_seen(const VlRandomizerState& into) const {
        const VlRandomizerState& rootr = into.m_nestedIntop ? *into.m_nestedIntop : into;
        return rootr.m_nestedSeen.count(this);
    }
    // Whether merging the objects of rand class handles into this randomizer, so a cycle of
    // handles back to its object is not merged again
    bool nested_busy() const { return m_nestedBusy; }
    void set_nested_busy(bool flag);
    // Shared across all instances; consulted instead of m_randmodep for vars marked via
    // mark_var_static().
    void set_static_randmode(const VlQueue<CData>& randmode) { m_static_randmodep = &randmode; }
    void mark_var_static(const char* const name) { m_staticVars.insert(name); }
#ifdef VL_DEBUG
    void dump() const;
#endif
};

//=============================================================================
// VlRandomizer: the randomizer of a class object. Most objects of a randomizable class never
// randomize, so its state is created on first use, and the registrations of its constructor
// that only name a variable, as of a scalar, wait for that.

class VlRandomizer VL_NOT_FINAL {
    // TYPES
    // A registration made before the state exists, made when state() creates it
    struct Pending final {
        void (*m_makep)(VlRandomizerState& state, const Pending& pending);  // Makes it
        void* m_varp;  // The variable, of write_var(); the rand_mode state, of set_randmode()
        std::string m_name;  // Of the variable
        const char* m_textp;  // The domain, of enum_domain()
        int m_width;  // Of write_var(); the lsb, of freeBits(); the lowest value, of enum_range()
        int m_dimension;  // Of write_var(); the width, of freeBits(); the highest, of enum_range()
        std::uint32_t m_randmodeIdx;  // Of write_var()
        std::uint32_t m_memberId = 0;  // Of name_member()
    };
    // Whether write_var() of a variable of type T registers only its address
    template <typename T>
    struct WritesAddress final
        : std::integral_constant<bool, std::is_integral<T>::value || VlIsVlWide<T>::value> {};

    // MEMBERS
    std::unique_ptr<VlRandomizerState> m_statep;  // Created by state()
    std::vector<Pending> m_pending;  // Registrations waiting for the state, in order

    // METHODS
    void createState() VL_ATTR_COLD;
    void addPending(Pending&& pending) {
        m_pending.push_back(std::move(pending));
#ifdef VL_DEBUG
        ++s_pendingAdded;
#endif
    }
#ifdef VL_DEBUG
    static std::atomic<uint64_t> s_pendingAdded;  // Registrations all randomizers recorded
    static std::atomic<uint64_t> s_statesCreated;  // States all randomizers created
#endif
    static std::unique_ptr<VlRandomizerState> stateCopy(const VlRandomizer& other) {
        if (!other.m_statep) return nullptr;
        std::unique_ptr<VlRandomizerState> statep{new VlRandomizerState{*other.m_statep}};
        // Sharing no other randomizer's samples unless operator= says so, as the copy may
        // outlive the randomizer the original shared
        statep->shareSamples(nullptr);
        statep->clearSizeLayerValues();
        return statep;
    }
    template <typename T>
    static void makeWrite(VlRandomizerState& state, const Pending& pending) {
        state.write_var(*static_cast<T*>(pending.m_varp), pending.m_width, pending.m_name,
                        pending.m_dimension, pending.m_randmodeIdx);
    }
    // Make a registration now if the state exists, else when it is created. Each is
    // idempotent, so one repeating the one before is not kept again.
    void pend(void (*makep)(VlRandomizerState&, const Pending&), const std::string& name,
              const char* textp = nullptr) {
        if (m_statep) {
            makep(*m_statep, Pending{makep, nullptr, name, textp, 0, 0, 0});
        } else if (m_pending.empty() || m_pending.back().m_makep != makep
                   || m_pending.back().m_name != name || m_pending.back().m_textp != textp) {
            addPending(Pending{makep, nullptr, name, textp, 0, 0, 0});
        }
    }
    // Set a rand_mode state now if the state exists, else when it is created. The state
    // keeps only the last one set, and no registration reads it, so one record is kept.
    void pendRandmode(void (*makep)(VlRandomizerState&, const Pending&),
                      const VlQueue<CData>& randmode) {
        void* const varp = const_cast<VlQueue<CData>*>(&randmode);
        if (m_statep) {
            makep(*m_statep, Pending{makep, varp, "", nullptr, 0, 0, 0});
            return;
        }
        for (Pending& pending : m_pending) {
            if (pending.m_makep == makep) {
                pending.m_varp = varp;
                return;
            }
        }
        addPending(Pending{makep, varp, "", nullptr, 0, 0, 0});
    }

public:
    // CONSTRUCTORS
    VlRandomizer() = default;
    ~VlRandomizer() = default;
    // A copy has a state only if the original has
    VlRandomizer(const VlRandomizer& other)
        : m_statep{stateCopy(other)}
        , m_pending{other.m_pending} {}
    VlRandomizer& operator=(const VlRandomizer& other) {
        if (this == &other) return *this;
        // A randomize() with copies the constraints of its object into its randomizer again
        // as it bounds sizes, keeping the soft constraints it holds (see hold_softs): only a
        // copy of the randomizer it was a copy of, so of the same constraints
        const std::unique_ptr<VlRandomizerState> oldp = std::move(m_statep);
        m_statep = stateCopy(other);
        if (m_statep) {
            // Before takeSoftHold, which records the source of this state
            m_statep->takeSizeLayerValues(oldp.get(), &other);
            m_statep->takeSoftHold(oldp.get(), &other);
            m_statep->shareSamples(other.m_statep.get());
        }
        m_pending = other.m_pending;
        return *this;
    }
    VlRandomizer(VlRandomizer&& other) = default;
    VlRandomizer& operator=(VlRandomizer&& other) = default;

    // METHODS
#ifdef VL_DEBUG
    // For tests: registrations recorded, and states created, by all randomizers
    static uint64_t pendingAdded() { return s_pendingAdded; }
    static uint64_t statesCreated() { return s_statesCreated; }
#endif
    // The state, created on first use
    VlRandomizerState& state() {
        if (VL_UNLIKELY(!m_statep)) createState();
        return *m_statep;
    }
    // See VlRandomizerState::stringKeyOrdinal
    QData stringKeyOrdinal(const std::string& key) { return state().stringKeyOrdinal(key); }
    // Registrations of the constructor
    template <typename T>
    typename std::enable_if<WritesAddress<T>::value, void>::type
    write_var(T& var, int width, const std::string& name, int dimension,
              std::uint32_t randmodeIdx = std::numeric_limits<std::uint32_t>::max()) {
        if (m_statep) {
            m_statep->write_var(var, width, name, dimension, randmodeIdx);
        } else if (m_pending.empty()
                   || m_pending.back().m_makep != &makeWrite<T> || m_pending.back().m_varp != &var
                   || m_pending.back().m_name != name || m_pending.back().m_width != width
                   || m_pending.back().m_dimension != dimension
                   || m_pending.back().m_randmodeIdx != randmodeIdx) {
            addPending(Pending{&makeWrite<T>, &var, name, nullptr, width, dimension, randmodeIdx});
        }
    }
    template <typename T, typename... T_Args>
    typename std::enable_if<!WritesAddress<T>::value, void>::type write_var(T& var,
                                                                            T_Args&&... args) {
        state().write_var(var, std::forward<T_Args>(args)...);
    }
    // After a copy, register the variables of the copy instead
    template <typename T>
    typename std::enable_if<WritesAddress<T>::value, void>::type update_var(T& var,
                                                                            const char* name) {
        if (!m_statep) {
            // The variable registered last of this name, as the state's update_var() replaces
            for (auto it = m_pending.rbegin(); it != m_pending.rend(); ++it) {
                if (it->m_makep == &makeWrite<T> && it->m_name == name) {
                    it->m_varp = &var;
                    return;
                }
            }
        }
        state().update_var(var, name);
    }
    template <typename T, typename... T_Args>
    typename std::enable_if<!WritesAddress<T>::value, void>::type update_var(T& var,
                                                                             T_Args&&... args) {
        state().update_var(var, std::forward<T_Args>(args)...);
    }
    void markSizeVar(const std::string& name) {
        pend([](VlRandomizerState& state, const Pending& p) { state.markSizeVar(p.m_name); },
             name);
    }
    void name_member(std::uint32_t id) {
        Pending pending{
            [](VlRandomizerState& state, const Pending& p) { state.name_member(p.m_memberId); },
            nullptr,
            "",
            nullptr,
            0,
            0,
            0};
        pending.m_memberId = id;
        if (m_statep) {
            pending.m_makep(*m_statep, pending);
        } else {
            addPending(std::move(pending));
        }
    }
    void markRandc(const std::string& name) {
        pend([](VlRandomizerState& state, const Pending& p) { state.markRandc(p.m_name); }, name);
    }
    void markRandcStatic(const std::string& name) {
        pend([](VlRandomizerState& state, const Pending& p) { state.markRandcStatic(p.m_name); },
             name);
    }
    void markScalar(const std::string& name) {
        pend([](VlRandomizerState& state, const Pending& p) { state.markScalar(p.m_name); }, name);
    }
    void freeBits(const std::string& name, IData lsb, IData width) {
        const Pending pending{[](VlRandomizerState& state, const Pending& p) {
                                  state.freeBits(p.m_name, p.m_width, p.m_dimension);
                              },
                              nullptr,
                              name,
                              nullptr,
                              static_cast<int>(lsb),
                              static_cast<int>(width),
                              0};
        if (m_statep) {
            pending.m_makep(*m_statep, pending);
        } else {
            addPending(Pending{pending});
        }
    }
    void enum_domain(const std::string& name, const char* domain) {
        pend([](VlRandomizerState& state,
                const Pending& p) { state.enum_domain(p.m_name, p.m_textp); },
             name, domain);
    }
    void enum_range(const std::string& name, IData lo, IData hi) {
        const Pending pending{[](VlRandomizerState& state, const Pending& p) {
                                  state.enum_range(p.m_name, static_cast<IData>(p.m_width),
                                                   static_cast<IData>(p.m_dimension));
                              },
                              nullptr,
                              name,
                              nullptr,
                              static_cast<int>(lo),
                              static_cast<int>(hi),
                              0};
        if (m_statep) {
            pending.m_makep(*m_statep, pending);
        } else {
            addPending(Pending{pending});
        }
    }
    void mark_var_static(const char* const name) {
        pend([](VlRandomizerState& state,
                const Pending& p) { state.mark_var_static(p.m_name.c_str()); },
             name);
    }
    void set_randmode(const VlQueue<CData>& randmode) {
        pendRandmode(
            [](VlRandomizerState& state, const Pending& p) {
                state.set_randmode(*static_cast<const VlQueue<CData>*>(p.m_varp));
            },
            randmode);
    }
    void set_static_randmode(const VlQueue<CData>& randmode) {
        pendRandmode(
            [](VlRandomizerState& state, const Pending& p) {
                state.set_static_randmode(*static_cast<const VlQueue<CData>*>(p.m_varp));
            },
            randmode);
    }

    // Those of another randomizer
    void randc_history_from(VlRandomizer& other) { state().randc_history_from(other.state()); }
    void randc_static_from(VlRandomizer& other) { state().randc_static_from(other.state()); }
    void randc_static_to(VlRandomizer& other) { state().randc_static_to(other.state()); }
    void nested_into(VlRandomizer& into, const std::string& path) {
        state().nested_into(into.state(), path);
    }
    void nested_into_keyed(VlRandomizer& into, const std::string& path) {
        state().nested_into(into.state(), path, true);
    }
    bool func_round_next(VlRandomizer& solvedr) {
        return state().func_round_next(solvedr.state());
    }
    void func_round_end(bool ok, VlRandomizer& solvedr) {
        state().func_round_end(ok, solvedr.state());
    }
    bool carry_size_exclusions(VlRandomizer& to) {
        return state().carry_size_exclusions(to.state());
    }
    bool nested_seen(VlRandomizer& into) { return state().nested_seen(into.state()); }
    void merge_nested(VlRandomizer& from, const std::string& path) {
        state().merge_nested(from.state(), path);
    }
    static std::pair<std::string, int> generateKey(const std::string& name, int idx) {
        return VlRandomizerState::generateKey(name, idx);
    }
    // The SMT-LIB sum of 'terms', which are 'termWidth' bits wide, as 'width' bits, each term
    // sign-extended if 'isSigned', else zero-extended
    static std::string sumText(const VlQueue<std::string>& terms, int termWidth, int width,
                               bool isSigned);
    // Those taking a braced list, which a forwarding template cannot
    void hard(std::string constraint, std::initializer_list<const char*> varNames = {},
              const char* filename = "", uint32_t linenum = 0, const char* source = "",
              uint32_t column = 0) {
        state().hard(std::move(constraint), varNames, filename, linenum, source, column);
    }
    void soft(std::string constraint, std::initializer_list<std::string> varNames,
              const char* filename = "", uint32_t linenum = 0, const char* source = "",
              uint32_t column = 0) {
        state().soft(std::move(constraint), varNames, filename, linenum, source, column);
    }
    void soft_dist(std::string constraint, std::initializer_list<std::string> varNames,
                   const char* filename = "", uint32_t linenum = 0, const char* source = "",
                   uint32_t column = 0) {
        state().soft_dist(std::move(constraint), varNames, filename, linenum, source, column);
    }
    void func_round_start(int lastRound,
                          std::initializer_list<VlRandomizerState::FuncArgRoundSpec> argRounds) {
        state().func_round_start(lastRound, argRounds);
    }
    bool func_args_ready(std::initializer_list<const char*> names) {
        return state().func_args_ready(names);
    }
#ifdef VL_DEBUG
    void dump() { state().dump(); }
#endif
    // The others, which create the state, as do const accessors
#define VL_RANDOMIZER_FORWARD(name) \
    template <typename... T_Args> \
    auto name(T_Args&&... args) \
        -> decltype(std::declval<VlRandomizerState&>().name(std::forward<T_Args>(args)...)) { \
        return state().name(std::forward<T_Args>(args)...); \
    }
    VL_RANDOMIZER_FORWARD(alias_random)
    VL_RANDOMIZER_FORWARD(array_size_ok)
    VL_RANDOMIZER_FORWARD(candidate)
    VL_RANDOMIZER_FORWARD(clearAll)
    VL_RANDOMIZER_FORWARD(clearConstraints)
    VL_RANDOMIZER_FORWARD(clear_arr_table)
    VL_RANDOMIZER_FORWARD(clear_elem_vars)
    VL_RANDOMIZER_FORWARD(clear_nested)
    VL_RANDOMIZER_FORWARD(clear_size_exclusions)
    VL_RANDOMIZER_FORWARD(clear_struct_arr)
    VL_RANDOMIZER_FORWARD(clear_var)
    VL_RANDOMIZER_FORWARD(clear_var_disabled)
    VL_RANDOMIZER_FORWARD(disable_soft)
    VL_RANDOMIZER_FORWARD(disable_soft_guarded)
    VL_RANDOMIZER_FORWARD(dist_add)
    VL_RANDOMIZER_FORWARD(dist_bucket)
    VL_RANDOMIZER_FORWARD(elemChain)
    VL_RANDOMIZER_FORWARD(elemTerm)
    VL_RANDOMIZER_FORWARD(end_prior)
    VL_RANDOMIZER_FORWARD(exclude_sizes)
    VL_RANDOMIZER_FORWARD(fail_pending)
    VL_RANDOMIZER_FORWARD(failed)
    VL_RANDOMIZER_FORWARD(fast_begin)
    VL_RANDOMIZER_FORWARD(fast_disable)
    VL_RANDOMIZER_FORWARD(fast_dist_pick)
    VL_RANDOMIZER_FORWARD(fast_queue)
    VL_RANDOMIZER_FORWARD(fast_range)
    VL_RANDOMIZER_FORWARD(fast_wide_range)
    VL_RANDOMIZER_FORWARD(fresh_const)
    VL_RANDOMIZER_FORWARD(func_round_final)
    VL_RANDOMIZER_FORWARD(hold_softs)
    VL_RANDOMIZER_FORWARD(inline_begin)
    VL_RANDOMIZER_FORWARD(inline_capture)
    VL_RANDOMIZER_FORWARD(inline_load)
    VL_RANDOMIZER_FORWARD(inline_pin)
    VL_RANDOMIZER_FORWARD(inline_resize)
    VL_RANDOMIZER_FORWARD(inline_site)
    VL_RANDOMIZER_FORWARD(inline_sized)
    VL_RANDOMIZER_FORWARD(inline_vars_begin)
    VL_RANDOMIZER_FORWARD(inline_vars_end)
    VL_RANDOMIZER_FORWARD(keep_prior)
    VL_RANDOMIZER_FORWARD(keep_solution)
    VL_RANDOMIZER_FORWARD(key_set)
    VL_RANDOMIZER_FORWARD(markHeldLookup)
    VL_RANDOMIZER_FORWARD(markResized)
    VL_RANDOMIZER_FORWARD(modifyMembers)
    VL_RANDOMIZER_FORWARD(nativeBegin)
    VL_RANDOMIZER_FORWARD(native_begin)
    VL_RANDOMIZER_FORWARD(native_on)
    VL_RANDOMIZER_FORWARD(native_range)
    VL_RANDOMIZER_FORWARD(nested_busy)
    VL_RANDOMIZER_FORWARD(next)
    VL_RANDOMIZER_FORWARD(next_check_only)
    VL_RANDOMIZER_FORWARD(next_size)
    VL_RANDOMIZER_FORWARD(null_read)
    VL_RANDOMIZER_FORWARD(own_object)
    VL_RANDOMIZER_FORWARD(pin_frozen)
    VL_RANDOMIZER_FORWARD(pin_frozen_prefix)
    VL_RANDOMIZER_FORWARD(pin_var)
    VL_RANDOMIZER_FORWARD(process_key)
    VL_RANDOMIZER_FORWARD(quiet_unsat)
    VL_RANDOMIZER_FORWARD(rand_unique)
    VL_RANDOMIZER_FORWARD(random_object)
    VL_RANDOMIZER_FORWARD(record_arr_table)
    VL_RANDOMIZER_FORWARD(record_struct_arr)
    VL_RANDOMIZER_FORWARD(release_inline)
    VL_RANDOMIZER_FORWARD(report_retry_failure)
    VL_RANDOMIZER_FORWARD(report_unsat)
    VL_RANDOMIZER_FORWARD(restore_solution)
    VL_RANDOMIZER_FORWARD(set_nested_busy)
    VL_RANDOMIZER_FORWARD(set_var_disabled)
    VL_RANDOMIZER_FORWARD(solveBefore)
    VL_RANDOMIZER_FORWARD(spread_alias)
    VL_RANDOMIZER_FORWARD(spread_begin)
    VL_RANDOMIZER_FORWARD(spread_defined)
    VL_RANDOMIZER_FORWARD(spread_guard)
    VL_RANDOMIZER_FORWARD(spread_held)
    VL_RANDOMIZER_FORWARD(spread_opaque)
    VL_RANDOMIZER_FORWARD(spread_row_begin)
    VL_RANDOMIZER_FORWARD(spread_row_guard)
    VL_RANDOMIZER_FORWARD(spread_sum)
    VL_RANDOMIZER_FORWARD(state_constr)
    VL_RANDOMIZER_FORWARD(table_begin)
    VL_RANDOMIZER_FORWARD(table_end)
    VL_RANDOMIZER_FORWARD(table_entry)
    VL_RANDOMIZER_FORWARD(table_term)
    VL_RANDOMIZER_FORWARD(termVarName)
    VL_RANDOMIZER_FORWARD(unique_domain)
    VL_RANDOMIZER_FORWARD(unique_range)
    VL_RANDOMIZER_FORWARD(unsat)
    VL_RANDOMIZER_FORWARD(updateMembers)
    VL_RANDOMIZER_FORWARD(update_arr_table)
    VL_RANDOMIZER_FORWARD(update_struct_arr)
    VL_RANDOMIZER_FORWARD(upper_bound)
    VL_RANDOMIZER_FORWARD(warn_ignored)
#undef VL_RANDOMIZER_FORWARD
};

//=============================================================================

// Light wrapper for RNG used by std::randomize() to support scope-level randomization.
class VlStdRandomizer final : public VlRandomizer {
    // MEMBERS
    VlRNGReseeds m_rng;  // Random number generator

public:
    // CONSTRUCTORS
    VlStdRandomizer() = default;
    ~VlStdRandomizer() = default;

private:
    // Wide type specialization (>64 bits)
    template <typename T>
    typename std::enable_if<VlIsVlWide<T>::value, bool>::type
    basicStdRandomizationImpl(T& value, size_t width) {
        VL_RANDOM_RNG_W(m_rng, width, value);
        // Mask off garbage bits in last word
        const int words = VL_WORDS_I(width);
        const int bitsInLastWord = width & VL_SIZEBITS_I;
        if (bitsInLastWord) value.at(words - 1) &= VL_MASK_I(bitsInLastWord);
        return true;
    }

    // Scalar type specialization (<=64 bits)
    template <typename T>
    typename std::enable_if<!VlIsVlWide<T>::value, bool>::type
    basicStdRandomizationImpl(T& value, size_t width) {
        if (width <= 32) {
            value = VL_MASK_I(width) & VL_RANDOM_RNG_I(m_rng);
        } else {
            value = VL_MASK_Q(width) & VL_RANDOM_RNG_Q(m_rng);
        }
        return true;
    }

public:
    // Scalar/wide randomization
    template <typename T>
    bool basicStdRandomization(T& value, size_t width) {
        return basicStdRandomizationImpl(value, width);
    }

    // Unpacked array randomization
    template <typename T_Unpacked, std::size_t N_Depth>
    bool basicStdRandomization(VlUnpacked<T_Unpacked, N_Depth>& value, size_t width) {
        for (size_t i = 0; i < N_Depth; ++i) { basicStdRandomization(value.operator[](i), width); }
        return true;
    }

    // Queue/dynamic array randomization
    template <typename T_Value, size_t N_MaxSize>
    bool basicStdRandomization(VlQueue<T_Value, N_MaxSize>& value, size_t width) {
        for (int i = 0; i < value.size(); ++i) { basicStdRandomization(value.atWrite(i), width); }
        return true;
    }

    // Associative array randomization
    template <typename T_Key, typename T_Value, typename T_KeyLess>
    bool basicStdRandomization(VlAssocArray<T_Key, T_Value, T_KeyLess>& value, size_t width) {
        T_Key key;
        for (int exists = value.first(key); exists; exists = value.next(key)) {
            basicStdRandomization(value.atWrite(key), width);
        }
        return true;
    }
    // Randc member of an unpacked struct: the value of its instance 'key' in 'cycles'
    template <typename T, typename T_Cycles>
    bool basicStdRandc(T& value, T_Cycles& cycles, uint64_t key) {
        value = cycles.randomize(m_rng, key);
        return true;
    }
    bool next() { return VlRandomizer::next(m_rng); }
    // Solve of the array sizes, before the final solve (next())
    bool next_size() { return VlRandomizer::next_size(m_rng); }
};

#endif  // Guard
