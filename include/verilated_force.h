// -*- mode: C++; c-file-style: "cc-mode" -*-
//*************************************************************************
//
// Code available from: https://verilator.org
//
// Copyright 2026-2026 by Wilson Snyder. This program is free software; you can
// redistribute it and/or modify it under the terms of either the GNU
// Lesser General Public License Version 3 or the Perl Artistic License
// Version 2.0.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: LGPL-3.0-only OR Artistic-2.0
//
//*************************************************************************
///
/// \file
/// \brief Verilator: Runtime support for force/release statements
///
/// This file provides runtime data structures for efficient dynamic
/// resolution of force/release statements. A sorted list of active
/// forces is maintained that can be efficiently queried and modified
/// at runtime.
///
//*************************************************************************

#ifndef VERILATOR_VERILATED_FORCE_H_
#define VERILATOR_VERILATED_FORCE_H_

#include "verilatedos.h"

#include <algorithm>
#include <cassert>
#include <cstddef>
#include <cstring>
#include <limits>
#include <type_traits>
#include <vector>

template <typename T>
using VlForceBaseType = typename std::remove_cv<typename std::remove_reference<T>::type>::type;

// VlForceRead - Helper functions to read a forced value
//
// These functions combine original value with forced values based on
// VlForceVec entries.
// This achieves O(k) complexity where k = number of active forces.

template <typename T>
struct VlForceTypeInfo final {
    using Type = VlForceBaseType<T>;
    static constexpr bool bitwise
        = std::is_integral<Type>::value || std::is_enum<Type>::value || VlIsVlWide<Type>::value;
    static constexpr bool unpackedArray = false;
};

template <typename T>
struct VlForceArrayIndexer final {
    static constexpr std::size_t size = 1;

    static T& elem(T& value, std::size_t) { return value; }
};

template <typename T, std::size_t N>
struct VlForceArrayIndexer<VlUnpacked<T, N>> final {
    static constexpr std::size_t size = N * VlForceArrayIndexer<T>::size;

    static auto& elem(VlUnpacked<T, N>& array, std::size_t index) {
        constexpr std::size_t subSize = VlForceArrayIndexer<T>::size;
        return VlForceArrayIndexer<T>::elem(array[index / subSize], index % subSize);
    }
};

template <typename T, std::size_t N>
struct VlForceTypeInfo<VlUnpacked<T, N>> final {
    using Type = VlUnpacked<T, N>;
    static constexpr bool bitwise = false;
    static constexpr bool unpackedArray = true;
};

template <typename T, bool = std::is_enum<T>::value>
struct VlForceStorageTypeOf final {
    using type = typename std::make_unsigned<T>::type;
};

template <typename T>
struct VlForceStorageTypeOf<T, true> final {
    using type = typename std::make_unsigned<typename std::underlying_type<T>::type>::type;
};

template <typename T>
using VlForceStorageType = typename VlForceStorageTypeOf<VlForceBaseType<T>>::type;

//=============================================================================
// VlForceVec - Vector of active force entries for a signal
//
// This class maintains a sorted vector of non-overlapping force entries.
// When a new force is added, it removes or trims existing entries that
// overlap with the new range. An entry of an element of an unpacked array
// may force a range of bits of the element: of its value if the element is
// bitwise, or of its storage, as of a member or bits of one, if the element
// is a structure of plain data.
//
// The generated code will:
// 1. Use addForce/release to update the active forces
// 2. Call a generated read function that iterates entries and evaluates RHS

// Written after the captured values of all forces of a variable are read, for continuous
// assignments reading the variable to depend on instead of on each; holds nothing
class VlForceDeps final {
public:
    void touch() {}
};

class VlForceVec final {
private:
    struct Entry final {
        int m_lsb;  // Inclusive lower bit for scalar path or element index for unpacked
        int m_msb;  // Inclusive upper bit for scalar path or element index for unpacked
        int m_rhsLsb;  // Destination index that maps to RHS index 0
        int m_rhsWidth;  // Original RHS bit span, retained when active ranges are trimmed
        const void* m_rhsDatap;  // Pointer to RHS storage
        int m_bitLsb = 0;  // Lowest bit of the element forced
        int m_bitMsb = 0;  // Highest bit of the element forced
        // Element width; 0 for whole elements, or minus the width of a whole element forced as a
        // bit range, which is read as a whole element until a bit range trims it
        int m_elemWidth = 0;
        int m_forceId = 0;  // Identifies the force statement without reading its RHS storage
        // The bits are of the storage of an element that is not bitwise, a structure of plain
        // data, and of the storage of the RHS
        bool m_storage = false;
    };

    std::vector<Entry> m_entries;  // Sorted by msb, non-overlapping

    static constexpr int ANY_WIDTH = std::numeric_limits<int>::max();  // RHS of any width

    std::vector<Entry>::iterator trimEntries(int lsb, int msb) {
        auto it = std::lower_bound(m_entries.begin(), m_entries.end(), lsb,
                                   [](const Entry& e, int bit) { return e.m_msb < bit; });
        while (it != m_entries.end() && it->m_lsb <= msb) {
            if (it->m_lsb < lsb && it->m_msb > msb) {
                Entry right = *it;
                right.m_lsb = msb + 1;
                it->m_msb = lsb - 1;
                return m_entries.insert(++it, right);
            }
            if (it->m_lsb < lsb) {
                it->m_msb = lsb - 1;
                ++it;
                continue;
            }
            if (it->m_msb > msb) {
                it->m_lsb = msb + 1;
                return it;
            }
            it = m_entries.erase(it);
        }
        return it;
    }

    std::size_t trimElementBitRange(int elem, int bitLsb, int bitMsb, bool storage) {
        auto it = std::lower_bound(m_entries.begin(), m_entries.end(), elem,
                                   [](const Entry& e, int idx) { return e.m_msb < idx; });
        while (it != m_entries.end() && it->m_lsb <= elem) {
            // The ranges of an element are all of its value, or all of its storage
            assert(it->m_elemWidth == 0 || it->m_storage == storage);
            if (it->m_elemWidth < 0) {
                it->m_elemWidth = -it->m_elemWidth;
                it->m_rhsLsb = 0;
                it->m_rhsWidth = it->m_elemWidth;
                it->m_bitMsb = it->m_elemWidth - 1;
            }
            if (it->m_elemWidth == 0 || it->m_bitMsb < bitLsb || it->m_bitLsb > bitMsb) {
                ++it;
                continue;
            }
            if (it->m_bitLsb < bitLsb && it->m_bitMsb > bitMsb) {
                Entry high = *it;
                high.m_bitLsb = bitMsb + 1;
                it->m_bitMsb = bitLsb - 1;
                m_entries.insert(it + 1, high);
                break;
            }
            if (it->m_bitLsb < bitLsb) {
                it->m_bitMsb = bitLsb - 1;
                ++it;
                continue;
            }
            if (it->m_bitMsb > bitMsb) {
                it->m_bitLsb = bitMsb + 1;
                break;
            }
            it = m_entries.erase(it);
        }
        auto ins = std::lower_bound(m_entries.begin(), m_entries.end(), elem,
                                    [](const Entry& e, int idx) { return e.m_msb < idx; });
        while (ins != m_entries.end() && ins->m_lsb <= elem
               && (ins->m_elemWidth == 0 || ins->m_bitLsb <= bitLsb)) {
            ++ins;
        }
        return static_cast<std::size_t>(ins - m_entries.begin());
    }

    template <typename T>
    static QData readRhs(const void* datap) {
        return *static_cast<const T*>(datap);
    }

    // Bits [rhsLsb +: width] of the RHS of entry, which is at most MaxWidth bits wide
    template <int MaxWidth>
    static QData extractRhsChunk(const Entry& entry, int rhsLsb, int width) {
        assert(width > 0 && width <= VL_QUADSIZE);
        assert(rhsLsb >= 0);

        const QData mask = static_cast<QData>(VL_MASK_Q(width));
        const int rhsWidth = entry.m_rhsWidth;
        const void* const datap = entry.m_rhsDatap;
        if (MaxWidth > VL_QUADSIZE && rhsWidth > VL_QUADSIZE) {
            WDataInP rhswp = WDataInP::external(static_cast<const EData*>(datap));
            return VL_SEL_QWII(rhsWidth, rhswp, rhsLsb, width) & mask;
        }
        // Read the storage as its own type, as a wider read is past its end
        QData rhsVal;
        if (MaxWidth > VL_IDATASIZE && rhsWidth > VL_IDATASIZE) {
            rhsVal = readRhs<QData>(datap);
        } else if (MaxWidth > VL_SHORTSIZE && rhsWidth > VL_SHORTSIZE) {
            rhsVal = readRhs<IData>(datap);
        } else if (MaxWidth > VL_BYTESIZE && rhsWidth > VL_BYTESIZE) {
            rhsVal = readRhs<SData>(datap);
        } else {
            rhsVal = readRhs<CData>(datap);
        }
        return (rhsVal >> rhsLsb) & mask;
    }

    // Cur with bits [lsb +: width] replaced by rhsChunk, an extractRhsChunk result
    template <typename T>
    static T applyBits(T cur, QData rhsChunk, int lsb, int width) {
        const T mask = static_cast<T>(static_cast<T>(VL_MASK_Q(width)) << lsb);
        return static_cast<T>((cur & ~mask) | (static_cast<T>(rhsChunk << lsb) & mask));
    }

    static void applyEntry(WDataOutP reswp, const Entry& entry, int entryLsb, int entryMsb,
                           int lsbOffset) {
        const int resLsb = entryLsb - lsbOffset;
        const int resMsb = entryMsb - lsbOffset;
        const int lword = VL_BITWORD_E(resLsb);
        const int hword = VL_BITWORD_E(resMsb);
        for (int word = lword; word <= hword; ++word) {
            const int wordLsb = word * VL_EDATASIZE;
            const int segLsb = std::max(resLsb, wordLsb);
            const int segMsb = std::min(resMsb, wordLsb + VL_EDATASIZE - 1);
            const int segWidth = segMsb - segLsb + 1;
            const int bitOffset = segLsb - wordLsb;
            const int rhsLsb = lsbOffset + segLsb - entry.m_rhsLsb;
            reswp[word]
                = applyBits(reswp[word], extractRhsChunk<ANY_WIDTH>(entry, rhsLsb, segWidth),
                            bitOffset, segWidth);
        }
    }

    template <typename T>
    static typename std::enable_if<!VlIsVlWide<T>::value && VlForceTypeInfo<T>::bitwise, T>::type
    applyEntry(T result, const Entry& entry) {
        using U = VlForceStorageType<T>;
        const int width = entry.m_msb - entry.m_lsb + 1;
        constexpr int bits = static_cast<int>(sizeof(U) * 8);
        const int rhsLsb = entry.m_lsb - entry.m_rhsLsb;
        const QData rhsChunk = extractRhsChunk<bits>(entry, rhsLsb, width);
        if (width >= bits) return static_cast<T>(static_cast<U>(rhsChunk));
        return static_cast<T>(applyBits(static_cast<U>(result), rhsChunk, entry.m_lsb, width));
    }

    template <typename T>
    static typename std::enable_if<!VlForceTypeInfo<T>::bitwise, T>::type
    applyEntry(T result, const Entry& entry) {
        // A value that is not bitwise is forced as a whole at index 0; an entry at a later index
        // forces a member, of another type, read by readIndex()
        if (entry.m_lsb != 0) return result;
        return *static_cast<const VlForceBaseType<T>*>(entry.m_rhsDatap);
    }

    template <typename Elem>
    static typename std::enable_if<!VlIsVlWide<Elem>::value && VlForceTypeInfo<Elem>::bitwise,
                                   Elem>::type
    blendElem(Elem cur, const Entry& e) {
        assert(!e.m_storage);
        const Entry bitEntry{e.m_bitLsb,   e.m_bitMsb, e.m_rhsLsb, e.m_rhsWidth,
                             e.m_rhsDatap, 0,          0,          0};
        return applyEntry(cur, bitEntry);
    }

    // Copy bits lsb to msb of the storage at dstp from the storage at srcp, from its bit 0 for
    // bit srcLsb
    static void copyStorageBits(void* dstp, const void* srcp, int srcLsb, int lsb, int msb) {
        unsigned char* const dp = static_cast<unsigned char*>(dstp);
        const unsigned char* const sp = static_cast<const unsigned char*>(srcp);
        if (lsb % 8 == 0 && (msb + 1) % 8 == 0 && srcLsb % 8 == 0) {
            std::memcpy(dp + lsb / 8, sp + (lsb - srcLsb) / 8, (msb - lsb + 1) / 8);
            return;
        }
        for (int byte = lsb / 8; byte <= msb / 8; ++byte) {
            const int bitLsb = std::max(lsb, byte * 8);
            const int width = std::min(msb, byte * 8 + 7) - bitLsb + 1;
            const int srcBit = bitLsb - srcLsb;
            unsigned bits = sp[srcBit / 8] >> (srcBit % 8);
            if (srcBit % 8 + width > 8) bits |= sp[srcBit / 8 + 1] << (8 - srcBit % 8);
            const unsigned mask = ((1U << width) - 1U) << (bitLsb % 8);
            dp[byte]
                = static_cast<unsigned char>((dp[byte] & ~mask) | ((bits << (bitLsb % 8)) & mask));
        }
    }

    template <typename Elem>
    static typename std::enable_if<!VlForceTypeInfo<Elem>::bitwise, Elem>::type
    blendElem(Elem cur, const Entry& e) {
        if (e.m_storage) {
            assert(e.m_bitMsb < static_cast<int>(sizeof(Elem) * 8));
            copyStorageBits(&cur, e.m_rhsDatap, e.m_rhsLsb, e.m_bitLsb, e.m_bitMsb);
            return cur;
        }
        // A bit range of an element of another type, as of a union, forces it as a whole value
        const Entry bitEntry{e.m_bitLsb,   e.m_bitMsb, e.m_rhsLsb, e.m_rhsWidth,
                             e.m_rhsDatap, 0,          0,          0};
        return applyEntry(cur, bitEntry);
    }

    template <typename Elem>
    static typename std::enable_if<VlIsVlWide<Elem>::value, Elem>::type blendElem(Elem cur,
                                                                                  const Entry& e) {
        assert(!e.m_storage);
        Elem res = cur;
        const Entry bitEntry{e.m_bitLsb,   e.m_bitMsb, e.m_rhsLsb, e.m_rhsWidth,
                             e.m_rhsDatap, 0,          0,          0};
        applyEntry(res, bitEntry, e.m_bitLsb, e.m_bitMsb, 0);
        return res;
    }

    // Whether the host stores the bytes of a value from its most significant one
    static constexpr bool bigEndian() {
#if defined(__BYTE_ORDER__) && defined(__ORDER_BIG_ENDIAN__)
        return __BYTE_ORDER__ == __ORDER_BIG_ENDIAN__;
#else
        return false;
#endif
    }
    // The storage bit of value bit 'bit' of a value stored in units of 'unitBytes' bytes
    static int storageBit(int bit, int unitBytes) {
        if (!bigEndian()) return bit;
        const int unitBits = 8 * unitBytes;
        const int unitBit = bit % unitBits;
        return bit - unitBit + (unitBytes - 1 - unitBit / 8) * 8 + unitBit % 8;
    }
    // Call f(storageLsb, storageMsb, rhsLsb) for the runs of storage bits of the bits bitLsb to
    // bitMsb of a part of an element starting at storage bit partBit, and of its RHS from its
    // bit 0, whose storage units are of the bytes in 'storage' (see addForce). Of a little
    // endian host, that is one run; of a big endian one, a run per byte of each.
    template <typename F>
    static void forEachStorageRun(int bitLsb, int bitMsb, int storage, int partBit, F f) {
        if (storage == 1 || !bigEndian()) {
            f(bitLsb, bitMsb, bitLsb);
            return;
        }
        assert(partBit % 8 == 0 && partBit <= bitLsb);
        int runLsb = bitLsb;
        for (int bit = bitLsb; bit <= bitMsb; ++bit) {
            const bool lastOfByte = (bit + 1) % 8 == 0 || (bit + 1 - bitLsb) % 8 == 0;
            if (bit < bitMsb && !lastOfByte) continue;
            const int lsb = partBit + storageBit(runLsb - partBit, storage >> 4);
            f(lsb, lsb + bit - runLsb, lsb - storageBit(runLsb - bitLsb, storage & 15));
            runLsb = bit + 1;
        }
    }

    // Force bits bitLsb to bitMsb, of its storage if 'storage', of element 'elem'
    void addElementBitForce(int elem, const void* rhsDatap, int rhsLsb, int bitLsb, int bitMsb,
                            int elemWidth, int forceId, bool storage) {
        if (bitLsb == 0 && bitMsb == elemWidth - 1) {
            // The RHS's bit 0 is the element's, as trimElementBitRange assumes when it turns
            // this entry into a bit range
            assert(rhsLsb == bitLsb);
            m_entries.insert(trimEntries(elem, elem), Entry{elem, elem, elem, 1, rhsDatap, 0, 0,
                                                            -elemWidth, forceId, storage});
            return;
        }
        const std::size_t at = trimElementBitRange(elem, bitLsb, bitMsb, storage);
        m_entries.insert(m_entries.begin() + at,
                         Entry{elem, elem, rhsLsb, bitMsb - rhsLsb + 1, rhsDatap, bitLsb, bitMsb,
                               elemWidth, forceId, storage});
    }

    template <typename T>
    typename std::enable_if<VlIsVlWide<T>::value>::type applyEntries(T& val) const {
        for (const auto& entry : m_entries) {
            applyEntry(val, entry, entry.m_lsb, entry.m_msb, 0);
        }
    }

    template <typename T>
    typename std::enable_if<!VlIsVlWide<T>::value>::type applyEntries(T& val) const {
        for (const auto& entry : m_entries) val = applyEntry(val, entry);
    }

    void readSel(int lbits, WDataInP valp, WDataOutP reswp, int lsb, int width) const {
        VL_SEL_WWII(width, lbits, reswp, valp, lsb, width);
        const int msb = lsb + width - 1;
        auto it = std::lower_bound(m_entries.begin(), m_entries.end(), lsb,
                                   [](const Entry& e, int bit) { return e.m_msb < bit; });
        while (it != m_entries.end() && it->m_lsb <= msb) {
            applyEntry(reswp, *it, std::max(it->m_lsb, lsb), std::min(it->m_msb, msb), lsb);
            ++it;
        }
    }

public:
    VlForceVec() = default;

    /// Whether any part of the procedural force with this ID still owns its target.
    bool hasForce(int forceId, int lsb, int msb) const {
        for (auto it = std::lower_bound(m_entries.begin(), m_entries.end(), lsb,
                                        [](const Entry& e, int bit) { return e.m_msb < bit; });
             it != m_entries.end() && it->m_lsb <= msb; ++it) {
            if (it->m_forceId == forceId) return true;
        }
        return false;
    }

    template <typename T>
    T read(const T& val) const {
        T result = val;
        if VL_CONSTEXPR_CXX17 (VlForceTypeInfo<T>::unpackedArray) {
            // Handling the case of a nested flattened array using recursion
            using ElemRef
                = decltype(VlForceArrayIndexer<T>::elem(result, static_cast<std::size_t>(0)));
            using Elem = VlForceBaseType<ElemRef>;
            for (const auto& entry : m_entries) {
                const int startIdx = entry.m_lsb;
                const int endIdx = entry.m_msb;
                for (int idx = startIdx; idx <= endIdx; idx++) {
                    const std::size_t uidx = static_cast<std::size_t>(idx);
                    Elem& dst = VlForceArrayIndexer<T>::elem(result, uidx);
                    if (entry.m_elemWidth <= 0) {
                        const Elem* const rhsBasep = static_cast<const Elem*>(entry.m_rhsDatap);
                        const int rhsIndex = idx - entry.m_rhsLsb;
                        dst = rhsBasep[rhsIndex];
                    } else {
                        dst = blendElem<Elem>(dst, entry);
                    }
                }
            }
            return result;
        }
        applyEntries(result);
        return result;
    }

    template <typename T>
    T readIndex(const T origVal, int index) const {
        if (m_entries.empty()) return origVal;

        T result = origVal;
        for (auto it = std::lower_bound(m_entries.begin(), m_entries.end(), index,
                                        [](const Entry& e, int idx) { return e.m_msb < idx; });
             it != m_entries.end() && it->m_lsb <= index; ++it) {
            if (it->m_elemWidth <= 0) {
                const int rhsIndex = index - it->m_rhsLsb;
                result = static_cast<const T*>(it->m_rhsDatap)[rhsIndex];
            } else {
                result = blendElem<T>(result, *it);
            }
        }
        return result;
    }

    IData readSelI(int lbits, WDataInP valp, int lsb, int width) const {
        IData result;
        readSel(lbits, valp, WDataOutP::external(reinterpret_cast<EData*>(&result)), lsb, width);
        result &= VL_MASK_I(width);
        return result;
    }

    QData readSelQ(int lbits, WDataInP valp, int lsb, int width) const {
        // Copy the words, as writing a QData through EData pointers breaks strict aliasing
        EData words[VL_WQ_WORDS_E];
        readSel(lbits, valp, WDataOutP::external(words), lsb, width);
        QData result;
        std::memcpy(&result, words, sizeof(result));
        return result & VL_MASK_Q(width);
    }

    template <std::size_t N_Words>
    VlWide<N_Words> readSelW(int lbits, WDataInP valp, int lsb, int width) const {
        VlWide<N_Words> result;
        readSel(lbits, valp, result, lsb, width);
        result[N_Words - 1] &= VL_MASK_E(width);
        return result;
    }

    void addForce(int lsb, int msb, const void* rhsDatap, int rhsLsb, int forceId) {
        assert(lsb <= msb);
        assert(rhsDatap);
        assert(rhsLsb <= lsb);

        auto it = trimEntries(lsb, msb);
        m_entries.insert(it, {lsb, msb, rhsLsb, msb - rhsLsb + 1, rhsDatap, 0, 0, 0, forceId});
    }

    // Force bits bitLsb to bitMsb of element lsb, which is msb, whose bit 0 the RHS has at bit
    // rhsLsb. 'storage' is 0 for bits of the value of a bitwise element; else they are bits of
    // the storage of a structure of plain data: 1 for whole values in it, as their bytes are
    // the RHS's; or of a value starting at storage bit partBit, for which 'storage' is 16 times
    // the bytes of the units it is stored in plus those of the RHS (see storageBit)
    void addForce(int lsb, int msb, const void* rhsDatap, int rhsLsb, int bitLsb, int bitMsb,
                  int elemWidth, int forceId, int storage = 0, int partBit = 0) {
        assert(lsb == msb);
        assert(rhsDatap);
        assert(elemWidth > 0);
        assert(0 <= bitLsb && bitLsb <= bitMsb && bitMsb < elemWidth);
        if (storage) {
            assert(rhsLsb == bitLsb);
            forEachStorageRun(bitLsb, bitMsb, storage, partBit,
                              [&](int runLsb, int runMsb, int runRhsLsb) {
                                  addElementBitForce(lsb, rhsDatap, runRhsLsb, runLsb, runMsb,
                                                     elemWidth, forceId, true);
                              });
            return;
        }
        addElementBitForce(lsb, rhsDatap, rhsLsb, bitLsb, bitMsb, elemWidth, forceId, false);
    }
    void release(int lsb, int msb) {
        assert(lsb <= msb);
        trimEntries(lsb, msb);
    }

    // Release bits bitLsb to bitMsb of element lsb, which is msb (see addForce)
    void release(int lsb, int msb, int bitLsb, int bitMsb, int storage = 0, int partBit = 0) {
        assert(lsb == msb);
        assert(bitLsb <= bitMsb);
        if (storage) {
            forEachStorageRun(bitLsb, bitMsb, storage, partBit, [&](int runLsb, int runMsb, int) {
                trimElementBitRange(lsb, runLsb, runMsb, true);
            });
            return;
        }
        trimElementBitRange(lsb, bitLsb, bitMsb, false);
    }
};

#endif  // guard
