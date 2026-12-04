// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);

  // A string replication with a negative count, which is not a constant expression, makes no
  // copies; so does an X count. An unsigned count with its top bit set is not negative.
  function automatic string pad(string s, int w);
    return {s, {((w - s.len()) / 2 - 2) {" "}}};
  endfunction
  function automatic string rep4(logic [3:0] n);
    return {n{"ab"}};
  endfunction
  function automatic string rep1(string s, logic signed [0:0] n);
    return {n{s}};
  endfunction
  function automatic string rep70(logic signed [69:0] n);
    return {n{"ab"}};
  endfunction
  function automatic string repe(longint n);
    return {n{""}};
  endfunction
  localparam string PAD_NEG = pad("SIZ", 5);
  localparam string PAD_POS = pad("SIZ", 13);
  localparam string REP_X = rep4(4'bx);
  localparam string REP_U = rep4(4'd9);
  localparam string REP_W_NEG = rep70(-70'sd1);
  localparam string REP_W_POS = rep70(70'sd3);
  localparam string REP_E_HUGE = repe(64'h1_0000_0000);
  initial begin
    `checks(pad("SIZ", 5), "SIZ");
    `checks(pad("SIZ", 13), "SIZ   ");
    `checks(PAD_NEG, "SIZ");
    `checks(PAD_POS, "SIZ   ");
    `checkd(REP_X.len(), 0);
    `checkd(REP_U.len(), 18);
    `checkd(REP_W_NEG.len(), 0);
    `checkd(REP_W_POS.len(), 6);
    `checkd(REP_E_HUGE.len(), 0);
  end

  // An empty string by a count of 2**32 or more makes no copies when folded too
  initial begin
    logic [69:0] u;
    string r;
    r = {64'h1_0000_0000{""}};
    `checkd(r.len(), 0);
    r = {65'h1_0000_0000_0000_0000{""}};
    `checkd(r.len(), 0);
    u = 70'd1 << 32;
    r = {u{""}};
    `checkd(r.len(), 0);
  end

  int cyc = 0;

  // Counts of each width and signedness, varying at runtime
  always @(posedge clk) begin
    logic signed [6:0] n7;
    logic signed [32:0] n33;
    longint n64;
    logic [2:0] u3;
    logic [32:0] u33;
    logic signed [0:0] n1;
    logic signed [69:0] n70;
    logic [69:0] u70;
    longint nhuge;
    string empty;
    string s1;
    string r;
    int exp;
    cyc <= cyc + 1;
    // Counts 2, 1, 0, -1, -2, -3
    n7 = 7'(2 - cyc);
    n33 = 33'(2 - cyc);
    n64 = 64'(2 - cyc);
    exp = (cyc < 2) ? 2 * (2 - cyc) : 0;
    r = {n7{"ab"}};
    `checkd(r.len(), exp);
    r = {(2 - cyc) {"ab"}};
    `checkd(r.len(), exp);
    r = {n33{"ab"}};
    `checkd(r.len(), exp);
    r = {n64{"ab"}};
    `checkd(r.len(), exp);
    n70 = 70'(2 - cyc);
    r = {n70{"ab"}};
    `checkd(r.len(), exp);
    // Counts 2 to 7
    u3 = 3'(cyc + 2);
    r = {u3{"ab"}};
    `checkd(r.len(), 2 * (cyc + 2));
    u33 = 33'(cyc);
    r = {u33{"ab"}};
    `checkd(r.len(), 2 * cyc);
    u70 = 70'(cyc);
    r = {u70{"ab"}};
    `checkd(r.len(), 2 * cyc);
    // A signed 1-bit count of 1 is -1
    s1 = $sformatf("ab%0d", cyc);
    r = rep1(s1, 1'b1);
    `checkd(r.len(), 0);
    n1 = 1'(cyc + 1);
    r = {n1{s1}};
    `checkd(r.len(), 0);
    // An empty string by a huge count
    nhuge = 64'(cyc) << 40;
    r = {nhuge{empty}};
    `checkd(r.len(), 0);
    u70 = 70'(1) << (64 + cyc);
    r = {u70{empty}};
    `checkd(r.len(), 0);
    if (cyc == 5) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
