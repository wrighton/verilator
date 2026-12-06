// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Writes through paths deeper than the C++ compiler's parenthesis limit reach their locations,
// and deep expressions around them still compile within that limit

class Item;
  int v;
endclass

typedef struct {
  int x;
  int a[2];
  Item h;
  int q[$];
} s130_t;
typedef struct {s130_t s;} s129_t;
typedef struct {s129_t s;} s128_t;
typedef struct {s128_t s;} s127_t;
typedef struct {s127_t s;} s126_t;
typedef struct {s126_t s;} s125_t;
typedef struct {s125_t s;} s124_t;
typedef struct {s124_t s;} s123_t;
typedef struct {s123_t s;} s122_t;
typedef struct {s122_t s;} s121_t;
typedef struct {s121_t s;} s120_t;
typedef struct {s120_t s;} s119_t;
typedef struct {s119_t s;} s118_t;
typedef struct {s118_t s;} s117_t;
typedef struct {s117_t s;} s116_t;
typedef struct {s116_t s;} s115_t;
typedef struct {s115_t s;} s114_t;
typedef struct {s114_t s;} s113_t;
typedef struct {s113_t s;} s112_t;
typedef struct {s112_t s;} s111_t;
typedef struct {s111_t s;} s110_t;
typedef struct {s110_t s;} s109_t;
typedef struct {s109_t s;} s108_t;
typedef struct {s108_t s;} s107_t;
typedef struct {s107_t s;} s106_t;
typedef struct {s106_t s;} s105_t;
typedef struct {s105_t s;} s104_t;
typedef struct {s104_t s;} s103_t;
typedef struct {s103_t s;} s102_t;
typedef struct {s102_t s;} s101_t;
typedef struct {s101_t s;} s100_t;
typedef struct {s100_t s;} s99_t;
typedef struct {s99_t s;} s98_t;
typedef struct {s98_t s;} s97_t;
typedef struct {s97_t s;} s96_t;
typedef struct {s96_t s;} s95_t;
typedef struct {s95_t s;} s94_t;
typedef struct {s94_t s;} s93_t;
typedef struct {s93_t s;} s92_t;
typedef struct {s92_t s;} s91_t;
typedef struct {s91_t s;} s90_t;
typedef struct {s90_t s;} s89_t;
typedef struct {s89_t s;} s88_t;
typedef struct {s88_t s;} s87_t;
typedef struct {s87_t s;} s86_t;
typedef struct {s86_t s;} s85_t;
typedef struct {s85_t s;} s84_t;
typedef struct {s84_t s;} s83_t;
typedef struct {s83_t s;} s82_t;
typedef struct {s82_t s;} s81_t;
typedef struct {s81_t s;} s80_t;
typedef struct {s80_t s;} s79_t;
typedef struct {s79_t s;} s78_t;
typedef struct {s78_t s;} s77_t;
typedef struct {s77_t s;} s76_t;
typedef struct {s76_t s;} s75_t;
typedef struct {s75_t s;} s74_t;
typedef struct {s74_t s;} s73_t;
typedef struct {s73_t s;} s72_t;
typedef struct {s72_t s;} s71_t;
typedef struct {s71_t s;} s70_t;
typedef struct {s70_t s;} s69_t;
typedef struct {s69_t s;} s68_t;
typedef struct {s68_t s;} s67_t;
typedef struct {s67_t s;} s66_t;
typedef struct {s66_t s;} s65_t;
typedef struct {s65_t s;} s64_t;
typedef struct {s64_t s;} s63_t;
typedef struct {s63_t s;} s62_t;
typedef struct {s62_t s;} s61_t;
typedef struct {s61_t s;} s60_t;
typedef struct {s60_t s;} s59_t;
typedef struct {s59_t s;} s58_t;
typedef struct {s58_t s;} s57_t;
typedef struct {s57_t s;} s56_t;
typedef struct {s56_t s;} s55_t;
typedef struct {s55_t s;} s54_t;
typedef struct {s54_t s;} s53_t;
typedef struct {s53_t s;} s52_t;
typedef struct {s52_t s;} s51_t;
typedef struct {s51_t s;} s50_t;
typedef struct {s50_t s;} s49_t;
typedef struct {s49_t s;} s48_t;
typedef struct {s48_t s;} s47_t;
typedef struct {s47_t s;} s46_t;
typedef struct {s46_t s;} s45_t;
typedef struct {s45_t s;} s44_t;
typedef struct {s44_t s;} s43_t;
typedef struct {s43_t s;} s42_t;
typedef struct {s42_t s;} s41_t;
typedef struct {s41_t s;} s40_t;
typedef struct {s40_t s;} s39_t;
typedef struct {s39_t s;} s38_t;
typedef struct {s38_t s;} s37_t;
typedef struct {s37_t s;} s36_t;
typedef struct {s36_t s;} s35_t;
typedef struct {s35_t s;} s34_t;
typedef struct {s34_t s;} s33_t;
typedef struct {s33_t s;} s32_t;
typedef struct {s32_t s;} s31_t;
typedef struct {s31_t s;} s30_t;
typedef struct {s30_t s;} s29_t;
typedef struct {s29_t s;} s28_t;
typedef struct {s28_t s;} s27_t;
typedef struct {s27_t s;} s26_t;
typedef struct {s26_t s;} s25_t;
typedef struct {s25_t s;} s24_t;
typedef struct {s24_t s;} s23_t;
typedef struct {s23_t s;} s22_t;
typedef struct {s22_t s;} s21_t;
typedef struct {s21_t s;} s20_t;
typedef struct {s20_t s;} s19_t;
typedef struct {s19_t s;} s18_t;
typedef struct {s18_t s;} s17_t;
typedef struct {s17_t s;} s16_t;
typedef struct {s16_t s;} s15_t;
typedef struct {s15_t s;} s14_t;
typedef struct {s14_t s;} s13_t;
typedef struct {s13_t s;} s12_t;
typedef struct {s12_t s;} s11_t;
typedef struct {s11_t s;} s10_t;
typedef struct {s10_t s;} s9_t;
typedef struct {s9_t s;} s8_t;
typedef struct {s8_t s;} s7_t;
typedef struct {s7_t s;} s6_t;
typedef struct {s6_t s;} s5_t;
typedef struct {s5_t s;} s4_t;
typedef struct {s4_t s;} s3_t;
typedef struct {s3_t s;} s2_t;
typedef struct {s2_t s;} s1_t;
typedef struct {s1_t s;} s0_t;

class Holder;
  s0_t o;
endclass

class ShortHolder;
  s12_t o;
endclass

class Receiver;
  task seth(ref Item h);
    h = new;
    h.v = 11;
  endtask
endclass

typedef struct {int q[$];} queue_t;
class Chain;
  Chain next;
  queue_t leaf;
endclass

typedef class Node;
typedef struct {Node link;} link_t;
class Node;
  Node next;
  link_t s;
endclass

module t;
  // Test: nested unpacked struct members under a class handle
  initial begin
    Holder c;
    c = new;
    c.o.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.x = 5;
    `checkd(c.o.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.x, 5);
    c.o.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.a[1] = 7;
    `checkd(c.o.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.a[1], 7);
    c.o.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.h = new;
    `checkd(c.o.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.h != null, 1);
    c.o.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.h.v = 9;
    `checkd(c.o.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.h.v, 9);
  end

  // Test: a class handle passed by reference through a deep path of struct members
  task automatic seth(ref Item h);
    h = new;
    h.v = 10;
  endtask
  initial begin
    ShortHolder c;
    Receiver r;
    c = new;
    r = new;
    seth(c.o.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.h);
    `checkd(c.o.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.h != null, 1);
    `checkd(c.o.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.h.v, 10);
    c.o.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.h = null;
    r.seth(c.o.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.h);
    `checkd(c.o.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.h != null, 1);
    `checkd(c.o.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.h.v, 11);
  end

  // Test: a struct member selected through a deep path of class handles
  initial begin
    Node n;
    n = new;
    n.next = n;
    n.s.link = n;
    n.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.s.link = null;
    `checkd(n.s.link == null, 1);
  end

  // Test: a deep conditional value calling a method that changes its queue
  initial begin
    bit kk[150];
    int vv[150];
    int q[$];
    int o;
    bit run;
    for (int i = 0; i < 150; ++i) vv[i] = i + 1;
    q.push_back(77);
    q.push_back(88);
    for (int i = 0; i < 2; ++i) begin
      run = i == 0;
      o = run ? (kk[0] ? vv[0] : (kk[1] ? vv[1] : (kk[2] ? vv[2] : (kk[3] ? vv[3] : (kk[4] ? vv[4] : (kk[5] ? vv[5] : (kk[6] ? vv[6] : (kk[7] ? vv[7] : (kk[8] ? vv[8] : (kk[9] ? vv[9] : (kk[10] ? vv[10] : (kk[11] ? vv[11] : (kk[12] ? vv[12] : (kk[13] ? vv[13] : (kk[14] ? vv[14] : (kk[15] ? vv[15] : (kk[16] ? vv[16] : (kk[17] ? vv[17] : (kk[18] ? vv[18] : (kk[19] ? vv[19] : (kk[20] ? vv[20] : (kk[21] ? vv[21] : (kk[22] ? vv[22] : (kk[23] ? vv[23] : (kk[24] ? vv[24] : (kk[25] ? vv[25] : (kk[26] ? vv[26] : (kk[27] ? vv[27] : (kk[28] ? vv[28] : (kk[29] ? vv[29] : (kk[30] ? vv[30] : (kk[31] ? vv[31] : (kk[32] ? vv[32] : (kk[33] ? vv[33] : (kk[34] ? vv[34] : (kk[35] ? vv[35] : (kk[36] ? vv[36] : (kk[37] ? vv[37] : (kk[38] ? vv[38] : (kk[39] ? vv[39] : (kk[40] ? vv[40] : (kk[41] ? vv[41] : (kk[42] ? vv[42] : (kk[43] ? vv[43] : (kk[44] ? vv[44] : (kk[45] ? vv[45] : (kk[46] ? vv[46] : (kk[47] ? vv[47] : (kk[48] ? vv[48] : (kk[49] ? vv[49] : (kk[50] ? vv[50] : (kk[51] ? vv[51] : (kk[52] ? vv[52] : (kk[53] ? vv[53] : (kk[54] ? vv[54] : (kk[55] ? vv[55] : (kk[56] ? vv[56] : (kk[57] ? vv[57] : (kk[58] ? vv[58] : (kk[59] ? vv[59] : (kk[60] ? vv[60] : (kk[61] ? vv[61] : (kk[62] ? vv[62] : (kk[63] ? vv[63] : (kk[64] ? vv[64] : (kk[65] ? vv[65] : (kk[66] ? vv[66] : (kk[67] ? vv[67] : (kk[68] ? vv[68] : (kk[69] ? vv[69] : (kk[70] ? vv[70] : (kk[71] ? vv[71] : (kk[72] ? vv[72] : (kk[73] ? vv[73] : (kk[74] ? vv[74] : (kk[75] ? vv[75] : (kk[76] ? vv[76] : (kk[77] ? vv[77] : (kk[78] ? vv[78] : (kk[79] ? vv[79] : (kk[80] ? vv[80] : (kk[81] ? vv[81] : (kk[82] ? vv[82] : (kk[83] ? vv[83] : (kk[84] ? vv[84] : (kk[85] ? vv[85] : (kk[86] ? vv[86] : (kk[87] ? vv[87] : (kk[88] ? vv[88] : (kk[89] ? vv[89] : (kk[90] ? vv[90] : (kk[91] ? vv[91] : (kk[92] ? vv[92] : (kk[93] ? vv[93] : (kk[94] ? vv[94] : (kk[95] ? vv[95] : (kk[96] ? vv[96] : (kk[97] ? vv[97] : (kk[98] ? vv[98] : (kk[99] ? vv[99] : (kk[100] ? vv[100] : (kk[101] ? vv[101] : (kk[102] ? vv[102] : (kk[103] ? vv[103] : (kk[104] ? vv[104] : (kk[105] ? vv[105] : (kk[106] ? vv[106] : (kk[107] ? vv[107] : (kk[108] ? vv[108] : (kk[109] ? vv[109] : (kk[110] ? vv[110] : (kk[111] ? vv[111] : (kk[112] ? vv[112] : (kk[113] ? vv[113] : (kk[114] ? vv[114] : (kk[115] ? vv[115] : (kk[116] ? vv[116] : (kk[117] ? vv[117] : (kk[118] ? vv[118] : (kk[119] ? vv[119] : (kk[120] ? vv[120] : (kk[121] ? vv[121] : (kk[122] ? vv[122] : (kk[123] ? vv[123] : (kk[124] ? vv[124] : (kk[125] ? vv[125] : (kk[126] ? vv[126] : (kk[127] ? vv[127] : (kk[128] ? vv[128] : (kk[129] ? vv[129] : (kk[130] ? vv[130] : (kk[131] ? vv[131] : (kk[132] ? vv[132] : (kk[133] ? vv[133] : (kk[134] ? vv[134] : (kk[135] ? vv[135] : (kk[136] ? vv[136] : (kk[137] ? vv[137] : (kk[138] ? vv[138] : (kk[139] ? vv[139] : (kk[140] ? vv[140] : (kk[141] ? vv[141] : (kk[142] ? vv[142] : (kk[143] ? vv[143] : (kk[144] ? vv[144] : (kk[145] ? vv[145] : (kk[146] ? vv[146] : (kk[147] ? vv[147] : (kk[148] ? vv[148] : (kk[149] ? vv[149] : q.pop_front())))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))) : 86;
      `checkd(o, run ? 77 : 86);
      `checkd(q.size(), 1);
    end
  end

  // Test: a deep conditional whose selected branch is not the one changing the queue
  initial begin
    Chain c;
    bit guard[150];
    int x;
    c = new;
    c.next = c;
    c.leaf.q.push_back(43);
    for (int i = 0; i < 2; ++i) begin
      guard[33] = i == 0;
      x = (guard[0] ? 99 : (guard[1] ? 99 : (guard[2] ? 99 : (guard[3] ? 99 : (guard[4] ? 99 : (guard[5] ? 99 : (guard[6] ? 99 : (guard[7] ? 99 : (guard[8] ? 99 : (guard[9] ? 99 : (guard[10] ? 99 : (guard[11] ? 99 : (guard[12] ? 99 : (guard[13] ? 99 : (guard[14] ? 99 : (guard[15] ? 99 : (guard[16] ? 99 : (guard[17] ? 99 : (guard[18] ? 99 : (guard[19] ? 99 : (guard[20] ? 99 : (guard[21] ? 99 : (guard[22] ? 99 : (guard[23] ? 99 : (guard[24] ? 99 : (guard[25] ? 99 : (guard[26] ? 99 : (guard[27] ? 99 : (guard[28] ? 99 : (guard[29] ? 99 : (guard[30] ? 99 : (guard[31] ? 99 : (guard[32] ? 99 : (guard[33] ? 99 : (guard[34] ? 99 : (guard[35] ? 99 : (guard[36] ? 99 : (guard[37] ? 99 : (guard[38] ? 99 : (guard[39] ? 99 : (guard[40] ? 99 : (guard[41] ? 99 : (guard[42] ? 99 : (guard[43] ? 99 : (guard[44] ? 99 : (guard[45] ? 99 : (guard[46] ? 99 : (guard[47] ? 99 : (guard[48] ? 99 : (guard[49] ? 99 : (guard[50] ? 99 : (guard[51] ? 99 : (guard[52] ? 99 : (guard[53] ? 99 : (guard[54] ? 99 : (guard[55] ? 99 : (guard[56] ? 99 : (guard[57] ? 99 : (guard[58] ? 99 : (guard[59] ? 99 : (guard[60] ? 99 : (guard[61] ? 99 : (guard[62] ? 99 : (guard[63] ? 99 : (guard[64] ? 99 : (guard[65] ? 99 : (guard[66] ? 99 : (guard[67] ? 99 : (guard[68] ? 99 : (guard[69] ? 99 : (guard[70] ? 99 : (guard[71] ? 99 : (guard[72] ? 99 : (guard[73] ? 99 : (guard[74] ? 99 : (guard[75] ? 99 : (guard[76] ? 99 : (guard[77] ? 99 : (guard[78] ? 99 : (guard[79] ? 99 : (guard[80] ? 99 : (guard[81] ? 99 : (guard[82] ? 99 : (guard[83] ? 99 : (guard[84] ? 99 : (guard[85] ? 99 : (guard[86] ? 99 : (guard[87] ? 99 : (guard[88] ? 99 : (guard[89] ? 99 : (guard[90] ? 99 : (guard[91] ? 99 : (guard[92] ? 99 : (guard[93] ? 99 : (guard[94] ? 99 : (guard[95] ? 99 : (guard[96] ? 99 : (guard[97] ? 99 : (guard[98] ? 99 : (guard[99] ? 99 : (guard[100] ? 99 : (guard[101] ? 99 : (guard[102] ? 99 : (guard[103] ? 99 : (guard[104] ? 99 : (guard[105] ? 99 : (guard[106] ? 99 : (guard[107] ? 99 : (guard[108] ? 99 : (guard[109] ? 99 : (guard[110] ? 99 : (guard[111] ? 99 : (guard[112] ? 99 : (guard[113] ? 99 : (guard[114] ? 99 : (guard[115] ? 99 : (guard[116] ? 99 : (guard[117] ? 99 : (guard[118] ? 99 : (guard[119] ? 99 : (guard[120] ? 99 : (guard[121] ? 99 : (guard[122] ? 99 : (guard[123] ? 99 : (guard[124] ? 99 : (guard[125] ? 99 : (guard[126] ? 99 : (guard[127] ? 99 : (guard[128] ? 99 : (guard[129] ? 99 : (guard[130] ? 99 : (guard[131] ? 99 : (guard[132] ? 99 : (guard[133] ? 99 : (guard[134] ? 99 : (guard[135] ? 99 : (guard[136] ? 99 : (guard[137] ? 99 : (guard[138] ? 99 : (guard[139] ? 99 : (guard[140] ? 99 : (guard[141] ? 99 : (guard[142] ? 99 : (guard[143] ? 99 : (guard[144] ? 99 : (guard[145] ? 99 : (guard[146] ? 99 : (guard[147] ? 99 : (guard[148] ? 99 : (guard[149] ? 99 : c.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.next.leaf.q.pop_front()))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))));
      `checkd(x, i == 0 ? 99 : 43);
      `checkd(c.leaf.q.size(), i == 0 ? 1 : 0);
    end
  end

  // Test: a write through a deep path from an element of an array of handles, in a conditional
  // operand, made only when the operand is
  initial begin
    Holder hs[];
    bit kk[2];
    int vv[2];
    int o;
    bit run;
    hs = new[1];
    hs[0] = new;
    hs[0].o.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.q.push_back(5);
    hs[0].o.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.q.push_back(6);
    for (int i = 0; i < 2; ++i) begin
      run = i == 1;
      o = run ? (kk[0] ? vv[0] : (kk[1] ? vv[1] : hs[0].o.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.q.pop_front())) : 86;
      `checkd(o, run ? 5 : 86);
      `checkd(hs[0].o.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.s.q.size(), run ? 1 : 2);
    end
  end

  initial begin
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
