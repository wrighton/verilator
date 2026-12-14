// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkk(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x key bits %0d\n", `__FILE__,`__LINE__, (gotv), (expv), $bits(key_t)); `stop; end while(0);
// verilog_format: on

// An index is converted as by assigning it to a variable of the index type (IEEE 1800-2023
// 7.8.4, 6.24.1): each index reaches the element of that variable's value
class Check #(
    type key_t = int
);
  // Indexes narrower than their index type are under test
  // verilator lint_off WIDTHEXPAND
  // verilator lint_off WIDTHTRUNC
  static task run(int neg, byte negByte, int unsigned pos, int intMax, int intMin);
    int map[key_t];
    key_t v;
    byte nineByte;
    `checkk(neg < 0, 1);
    v = neg;
    map[neg] = 1;
    `checkk(map[v], 1);
    `checkk(map.exists(neg), 1);
    map.delete(neg);
    `checkk(map.num(), 0);
    v = negByte;
    map[negByte] = 1;
    `checkk(map[v], 1);
    `checkk(map.exists(negByte), 1);
    map.delete(negByte);
    `checkk(map.num(), 0);
    v = pos;
    map[pos] = 1;
    `checkk(map[v], 1);
    `checkk(map.exists(pos), 1);
    map.delete(pos);
    `checkk(map.num(), 0);
    v = intMax + 1;
    map[intMax+1] = 1;
    `checkk(map[v], 1);
    `checkk(map.exists(intMax + 1), 1);
    map.delete(intMax + 1);
    `checkk(map.num(), 0);
    v = intMin - 1;
    map[intMin-1] = 1;
    `checkk(map[v], 1);
    `checkk(map.exists(intMin - 1), 1);
    map.delete(intMin - 1);
    `checkk(map.num(), 0);
    v = pos + 1;
    map[pos+1] = 1;
    `checkk(map[v], 1);
    `checkk(map.exists(pos + 1), 1);
    map.delete(pos + 1);
    `checkk(map.num(), 0);
    v = negByte + pos;
    map[negByte+pos] = 1;
    `checkk(map[v], 1);
    `checkk(map.exists(negByte + pos), 1);
    map.delete(negByte + pos);
    `checkk(map.num(), 0);
    // ... also signed operations, the same in each access
    nineByte = byte'(negByte * 4 - 1);
    v = nineByte / negByte;
    map[nineByte/negByte] = 1;
    `checkk(map[v], 1);
    `checkk(map.exists(nineByte / negByte), 1);
    map.delete(nineByte / negByte);
    `checkk(map.num(), 0);
    v = nineByte % negByte;
    map[nineByte%negByte] = 1;
    `checkk(map[v], 1);
    `checkk(map.exists(nineByte % negByte), 1);
    map.delete(nineByte % negByte);
    `checkk(map.num(), 0);
    v = nineByte >>> 1;
    map[nineByte>>>1] = 1;
    `checkk(map[v], 1);
    `checkk(map.exists(nineByte >>> 1), 1);
    map.delete(nineByte >>> 1);
    `checkk(map.num(), 0);
    v = 8'shfe;
    map[8'shfe] = 1;
    `checkk(map[v], 1);
    `checkk(map.exists(8'shfe), 1);
    map.delete(8'shfe);
    `checkk(map.num(), 0);
    // ... also the keys of an associative array pattern
    map = '{8'shfe: 1, 5: 2};
    `checkk(map[negByte], 1);
    `checkk(map.exists(8'shfe), 1);
    `checkk(map.num(), 2);
  endtask
  // verilator lint_on WIDTHTRUNC
  // verilator lint_on WIDTHEXPAND
endclass

module t;

  typedef longint unsigned ulong_t;
  typedef bit [32:0] bit33_t;
  typedef logic [39:0] logic40_t;
  typedef bit [63:0] bit64_t;
  typedef logic [64:0] logic65_t;
  typedef bit [127:0] bit128_t;
  typedef bit signed [32:0] sbit33_t;
  typedef logic signed [39:0] slogic40_t;
  typedef bit signed [127:0] sbit128_t;

  initial begin
    int neg;
    byte negByte;
    int unsigned pos;
    int intMax;
    int intMin;
    // Values not known before run time
    neg = $urandom_range(0, 0) - 1;
    negByte = byte'(neg - 1);
    pos = int'(neg);
    intMax = int'(pos >> 1);
    intMin = intMax + 1;
    Check#(ulong_t)::run(neg, negByte, pos, intMax, intMin);
    Check#(time)::run(neg, negByte, pos, intMax, intMin);
    Check#(bit33_t)::run(neg, negByte, pos, intMax, intMin);
    Check#(logic40_t)::run(neg, negByte, pos, intMax, intMin);
    Check#(bit64_t)::run(neg, negByte, pos, intMax, intMin);
    Check#(logic65_t)::run(neg, negByte, pos, intMax, intMin);
    Check#(bit128_t)::run(neg, negByte, pos, intMax, intMin);
    Check#(longint)::run(neg, negByte, pos, intMax, intMin);
    Check#(int)::run(neg, negByte, pos, intMax, intMin);
    Check#(shortint)::run(neg, negByte, pos, intMax, intMin);
    Check#(sbit33_t)::run(neg, negByte, pos, intMax, intMin);
    Check#(slogic40_t)::run(neg, negByte, pos, intMax, intMin);
    Check#(sbit128_t)::run(neg, negByte, pos, intMax, intMin);
    begin
      // Expected keys
      int ulongMap[longint unsigned];
      int longMap[longint];
      int shortMap[shortint];
      longint unsigned ku;
      shortint kh;
      // verilator lint_off WIDTHTRUNC
      ulongMap[neg] = 1;
      ulongMap[intMax+1] = 2;
      ulongMap[pos] = 3;
      longMap[intMax+1] = 4;
      longMap[intMin-1] = 5;
      shortMap[neg] = 6;
      // verilator lint_on WIDTHTRUNC
      `checkh(ulongMap.first(ku), 1);
      `checkh(ku, 64'h0000_0000_8000_0000);
      `checkh(ulongMap.next(ku), 1);
      `checkh(ku, 64'h0000_0000_ffff_ffff);
      `checkh(ulongMap.next(ku), 1);
      `checkh(ku, 64'hffff_ffff_ffff_ffff);
      `checkh(longMap.exists(64'sh0000_0000_8000_0000), 1);
      `checkh(longMap.exists(64'shffff_ffff_7fff_ffff), 1);
      `checkh(longMap.num(), 2);
      `checkh(shortMap.first(kh), 1);
      `checkh(kh, 16'hffff);
      ulongMap = '{-1: 1, 32'hffff_ffff: 2, 8'shfe: 3};
      `checkh(ulongMap.first(ku), 1);
      `checkh(ku, 64'h0000_0000_ffff_ffff);
      `checkh(ulongMap.next(ku), 1);
      `checkh(ku, 64'hffff_ffff_ffff_fffe);
      `checkh(ulongMap.next(ku), 1);
      `checkh(ku, 64'hffff_ffff_ffff_ffff);
    end
    begin
      // Pattern keys of several operands narrower than the index type
      localparam byte SB = -100;
      localparam bit [7:0] UB = 8'd200;
      localparam bit C = 1'b1;
      int uintKeyMap[int unsigned];
      int longKeyMap[longint];
      uintKeyMap = '{SB + SB: 1, -SB: 2, SB * SB: 3};
      `checkh(uintKeyMap.exists(32'hffff_ff38), 1);
      `checkh(uintKeyMap.exists(32'h64), 1);
      `checkh(uintKeyMap.exists(32'h2710), 1);
      `checkh(uintKeyMap.num(), 3);
      longKeyMap = '{SB + UB: 1, C ? SB : UB: 2};
      `checkh(longKeyMap.exists(64'h164), 1);
      `checkh(longKeyMap.exists(64'h9c), 1);
      `checkh(longKeyMap.num(), 2);
    end
    begin
      // Pattern keys of their own signedness, as wide as the index type
      localparam int SI = -9;
      localparam bit signed [3:0] S4 = -8;
      localparam logic signed [30:0] B31 = -1;
      localparam logic signed [62:0] B63 = -1;
      int keyQueue[$];
      int keyDyn[];
      int uintKeyMap[int unsigned];
      int intKeyMap[int];
      uintKeyMap = '{SI >>> 1: 1, SI / 2: 2, SI % 2: 3};
      `checkh(uintKeyMap.exists(32'hffff_fffb), 1);
      `checkh(uintKeyMap.exists(32'hffff_fffc), 1);
      `checkh(uintKeyMap.exists(32'hffff_ffff), 1);
      `checkh(uintKeyMap.num(), 3);
      uintKeyMap = '{S4 >>> 1: 1};
      `checkh(uintKeyMap.exists(32'hffff_fffc), 1);
      // An unsigned key whose signed operand is not sign extended, for each kind of keyed array
      intKeyMap = '{((B31 + 32'd1) >> 31): 1};
      `checkh(intKeyMap.exists(1), 1);
      `checkh(intKeyMap.num(), 1);
      keyQueue = '{((B63 + 64'd1) >> 63): 12, default: 7};
      `checkh(keyQueue.size(), 2);
      `checkh(keyQueue[1], 12);
      keyDyn = new[2] ('{((B63 + 64'd1) >> 63): 12, default: 7});
      `checkh(keyDyn[0], 7);
      `checkh(keyDyn[1], 12);
    end
    begin
      // A signed index as wide as an unsigned index type, the same in each access
      int unsigned uintMap[int unsigned];
      int n;
      int d;
      n = -9;
      d = 2;
      uintMap[n / d] = 1;
      uintMap[n % d] = 2;
      uintMap[n >>> 1] = 3;
      `checkh(uintMap.exists(n / d), 1);
      `checkh(uintMap.exists(n % d), 1);
      `checkh(uintMap.exists(n >>> 1), 1);
      uintMap.delete(n / d);
      uintMap.delete(n % d);
      uintMap.delete(n >>> 1);
      `checkh(uintMap.num(), 0);
    end
    begin
      // Keys from method calls, the same in each access
      int queue[$];
      string str;
      int map[longint unsigned];
      longint unsigned k;
      queue = '{1, 2, 3};
      str = "ab";
      map[queue.size()] = 1;
      map[str.len()] = 2;
      `checkh(map.exists(queue.size()), 1);
      map.delete(str.len());
      `checkh(map.num(), 1);
      `checkh(map.first(k), 1);
      `checkh(k, 64'd3);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
