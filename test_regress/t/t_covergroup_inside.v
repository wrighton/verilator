// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkr(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=%f exp=%f\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Function calls with side effects, in the 'inside' and name() of what a covergroup samples. Each is
// evaluated once when it is sampled (IEEE 1800-2023 19.5).

class Embedded;
  int value;
  int calls;
  covergroup cg;
    cp: coverpoint int'(get_value() inside {2, [5 : 7]}) {bins yes = {1};}
  endgroup
  function new(int value);
    this.value = value;
    cg = new;
  endfunction
  function int get_value();
    ++calls;
    return value;
  endfunction
endclass

module t (
    input clk
);
  typedef enum {
    RED,
    GREEN,
    BLUE
  } color_t;

  // Of a function declared later, which is called from two covergroups and from other code
  covergroup cg_shared;
    cp: coverpoint is_low(2) {bins no = {0}; bins yes = {1};}
  endgroup
  covergroup cg_shared_iff;
    cp: coverpoint cyc iff (is_low(2) == 1) {bins values[] = {[0 : 3]};}
  endgroup
  covergroup cg_recursive;
    cp: coverpoint sum_low(3) {bins six = {6}; bins other = default;}
  endgroup

  int cyc = 0;
  int calls = 0;
  int cross_calls = 0;

  function automatic int get_cyc();
    ++calls;
    return cyc;
  endfunction
  function automatic int is_low(input int limit);
    return int'(get_cyc() inside {[0 : limit - 1]});
  endfunction
  function automatic int sum_low(input int count);
    if (count == 0 || !(get_cyc() inside {0, 2})) return 0;
    return count + sum_low(count - 1);
  endfunction
  function automatic bit signed [3:0] get_signed(input bit signed [3:0] value);
    ++calls;
    return value;
  endfunction
  function automatic int get_cross_cyc();
    ++cross_calls;
    return cyc;
  endfunction

  covergroup cg_value;
    cp: coverpoint int'(get_cyc() inside {1, 2}) {bins no = {0}; bins yes = {1};}
  endgroup
  covergroup cg_iff;
    cp: coverpoint cyc iff (get_cyc() inside {1, 2}) {bins values[] = {[0 : 3]};}
  endgroup
  covergroup cg_bins_iff;
    cp: coverpoint cyc {bins odd = {1, 3} iff (get_cyc() inside {[2 : 5]}); bins never = {9};}
  endgroup
  covergroup cg_cross;
    cp_a: coverpoint cyc {bins values[] = {[0 : 3]};}
    cp_b: coverpoint int'(get_cyc() inside {[0 : 3]}) {bins yes = {1};}
    cross_ab: cross cp_a, cp_b iff (get_cross_cyc() inside {0, 3});
  endgroup
  covergroup cg_cross_bins;
    cp_a: coverpoint cyc {bins low = {0, 1}; bins high = {2, 3};}
    cp_b: coverpoint cyc {bins all = {[0 : 3]};}
    cross_ab: cross cp_a, cp_b{
      bins low = binsof (cp_a.low) iff (get_cyc() inside {0, 1});
      bins high = binsof (cp_a.high) iff (get_cyc() inside {0, 1});
    }
  endgroup
  covergroup cg_signed;
    cp: coverpoint cyc iff (get_signed(4'(cyc)) inside {1, 2, -3}) {bins values[] = {[0 : 3]};}
  endgroup
  covergroup cg_name;
    cp: coverpoint int'(color_t'(get_cyc() % 3).name() == "BLUE") {bins no = {0}; bins yes = {1};}
  endgroup
  covergroup cg_args(int last) with function sample (int offset);
    cp: coverpoint int'((get_cyc() + offset) inside {[10 : last]}) {bins no = {0}; bins yes = {1};}
  endgroup

  cg_shared shared = new;
  cg_shared_iff shared_iff = new;
  cg_recursive recursive = new;
  cg_value value = new;
  cg_iff guarded = new;
  cg_bins_iff bins_guarded = new;
  cg_cross crossed = new;
  cg_cross_bins cross_bins = new;
  cg_signed signed_iff = new;
  cg_name name = new;
  cg_args args_low = new(12);
  cg_args args_none = new(9);
  Embedded embedded_in = new(6);
  Embedded embedded_out = new(4);

  always @(posedge clk) begin
    calls = 0;
    cross_calls = 0;
    value.sample();
    `checkd(calls, 1);
    guarded.sample();
    `checkd(calls, 2);
    crossed.sample();
    `checkd(calls, 3);
    `checkd(cross_calls, 1);
    args_low.sample(10);
    args_none.sample(10);
    `checkd(calls, 5);
    embedded_in.cg.sample();
    embedded_out.cg.sample();
    `checkd(embedded_in.calls, cyc + 1);
    `checkd(embedded_out.calls, cyc + 1);
    calls = 0;
    cross_bins.sample();
    `checkd(calls, 2);
    signed_iff.sample();
    `checkd(calls, 3);
    calls = 0;
    shared.sample();
    shared_iff.sample();
    `checkd(is_low(2), cyc < 2 ? 1 : 0);
    `checkd(calls, 3);
    recursive.sample();
    `checkd(calls, cyc % 2 == 0 ? 6 : 4);
    `checkd(sum_low(3), cyc % 2 == 0 ? 6 : 0);
    bins_guarded.sample();
    name.sample();

    cyc <= cyc + 1;
    if (cyc == 3) begin
      `checkr(shared.get_inst_coverage(), 100.0);
      `checkr(shared_iff.get_inst_coverage(), 50.0);  // 0 and 1 of 0 to 3
      `checkr(recursive.get_inst_coverage(), 100.0);
      `checkr(value.get_inst_coverage(), 100.0);
      `checkr(guarded.get_inst_coverage(), 50.0);  // 1 and 2 of 0 to 3
      `checkr(bins_guarded.get_inst_coverage(), 50.0);
      `checkr(crossed.cross_ab.get_inst_coverage(), 50.0);  // 0 and 3 of 0 to 3
      `checkr(cross_bins.cross_ab.get_inst_coverage(), 50.0);  // Only low
      `checkr(signed_iff.get_inst_coverage(), 50.0);  // 1 and 2 of 0 to 3
      `checkr(name.get_inst_coverage(), 100.0);
      `checkr(args_low.get_inst_coverage(), 100.0);
      `checkr(args_none.get_inst_coverage(), 50.0);
      `checkr(embedded_in.cg.get_inst_coverage(), 100.0);
      `checkr(embedded_out.cg.get_inst_coverage(), 0.0);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
