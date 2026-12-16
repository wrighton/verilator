// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Bit-stream casts to string from unpacked types, and of a string to a queue or dynamic array
// (IEEE 1800-2023 6.24.3)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);
  typedef string str_t;
  typedef struct {
    logic [7:0] a;
    logic [7:0] b;
  } us_t;
  typedef struct {
    us_t s;
    logic [7:0] c;
  } nest_t;

  int cyc = 0;
  us_t us;
  nest_t ns;
  logic [7:0] ua[2];
  logic [7:0] uad[2:1];
  logic [7:0] ua2[2][2];
  logic [7:0] b9[9];
  logic [15:0] v;
  int calls = 0;
  string str;

  // Of constants, so folded when elaborated
  localparam string S = "ab";
  localparam string SCast = string'(S);
  localparam string STypedef = str_t'(S);
  localparam string SLiteral = string'("abc");
  localparam string SPacked = string'(16'h6162);
  localparam string SOdd = string'(12'h162);
  localparam bit SPercentEq = $sformatf("%s", string'("a%%b")) == "a%%b";
  localparam bit SEq = string'(S) == "ab";
  localparam bit SFormatEq = $sformatf("%s", string'(S)) == "ab";
  localparam bit SLiteralEq = string'("abc") == "abc";

  function automatic string getStr();
    return str;
  endfunction

  function automatic us_t getUs();
    ++calls;
    return us;
  endfunction

  // A string's bytes regrouped, index 0 first, into elements of other than a byte, whose number
  // is known only at run time
  typedef bit [5:0] six_t[];
  typedef shortint words_t[$];
  initial begin
    automatic string s;
    automatic six_t six;
    automatic words_t words;
    s = $sformatf("ab%c", 8'h63 + 8'($urandom_range(0, 0)));
    six = six_t'(s);
    `checkd(six.size(), 4);
    `checkh(six[0], 6'b011000);
    `checkh(six[1], 6'b010110);
    `checkh(six[2], 6'b001001);
    `checkh(six[3], 6'b100011);
    s = "cd";
    words = words_t'(s);
    `checkd(words.size(), 1);
    `checkh(words[0], 16'h6364);
    s = {s, "ef"};
    words = words_t'(s);
    `checkd(words.size(), 2);
    `checkh(words[1], 16'h6566);
    s = "";
    six = six_t'(s);
    `checkd(six.size(), 0);
    words = words_t'(s);
    `checkd(words.size(), 0);
  end

  // The $cast function assigns such a string only if its bits are a whole number of the
  // elements, else it returns 0 and leaves its destination unchanged (IEEE 1800-2023 6.24.2)
  int castCalls = 0;
  function automatic string castSource(string s);
    ++castCalls;
    return s;
  endfunction
  initial begin
    automatic string s = "cd";
    automatic words_t words = '{16'h1111};
    automatic six_t six;
    `checkd($cast(words, s), 1);
    `checkd(words.size(), 1);
    `checkh(words[0], 16'h6364);
    s = {s, "e"};
    `checkd($cast(words, s), 0);
    `checkd(words.size(), 1);
    `checkh(words[0], 16'h6364);
    `checkd($cast(six, s), 1);
    `checkd(six.size(), 4);
    `checkh(six[0], 6'b011000);
    s = {s, "f"};
    `checkd($cast(six, s), 0);
    `checkd(six.size(), 4);
    `checkd($cast(words, castSource(s)), 1);
    `checkd(castCalls, 1);
    `checkh(words[1], 16'h6566);
  end

  // Elements wider than 64 bits
  typedef bit [64:0] wide_t[];
  initial begin
    automatic string s = {65{"A"}};
    automatic bit [519:0] all = {65{8'h41}};
    automatic wide_t wide = wide_t'(s);
    `checkd(wide.size(), 8);
    for (int i = 0; i < 8; ++i) `checkh(wide[i], all[519-65*i-:65]);
  end

  // A cast whose value is not needed, used only as a type or in a branch never taken
  string typeStr = "AB";
  words_t typeWords;
  var type (words_t'(typeStr)) typedWords;
  typedef type (words_t'(typeStr)) typed_words_t;
  initial begin
    automatic typed_words_t alsoTyped;
    typeWords = '{16'habcd};
    typedWords = '{16'h4142};
    alsoTyped = '{16'h4344};
    `checks($typename(words_t'(typeStr)), $typename(typeWords));
    if (1'b0) typeWords = words_t'(typeStr);
    `checkd(typeWords.size(), 1);
    `checkh(typeWords[0], 16'habcd);
    `checkh(typedWords[0], 16'h4142);
    `checkh(alsoTyped[0], 16'h4344);
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 0) begin
      us <= '{"A" + cyc[7:0], "B"};
      ns <= '{'{"A", "B"}, "K" + cyc[7:0]};
      ua <= '{"C" + cyc[7:0], "D"};
      uad[2] <= "E" + cyc[7:0];
      uad[1] <= "F";
      ua2 <= '{'{"G" + cyc[7:0], "H"}, '{"I", "J"}};
      v <= {"L" + cyc[7:0], "M"};
      for (int i = 0; i < 9; ++i) b9[i] <= "a" + cyc[7:0] + 8'(i);
      str <= $sformatf("N%0d", cyc);
    end
    else if (cyc == 1) begin
      `checks(string'(us), "AB");
      `checks(str_t'(us), "AB");
      `checks(string'(ns), "ABK");
      `checks(string'(ua), "CD");
      `checks(str_t'(ua), "CD");
      `checks(string'(uad), "EF");
      `checks(string'(ua2), "GHIJ");
      `checks(string'(b9), "abcdefghi");
      `checks({string'(ua), "x"}, "CDx");
      `checks(string'({>>{v}}), "LM");
      `checks(string'({<<8{v}}), "ML");
      `checks(string'(getUs()), "AB");
      `checkd(calls, 1);
      // Of a string
      `checks(string'(str), "N0");
      `checks(str_t'(str), "N0");
      `checks(string'(getStr()), "N0");
      // Of constants
      `checks(SCast, "ab");
      `checks(STypedef, "ab");
      `checks(SLiteral, "abc");
      `checks(SPacked, "ab");
      `checkd(SEq, 1'b1);
      `checkd(SFormatEq, 1'b1);
      `checkd(SLiteralEq, 1'b1);
      `checks(SOdd, "\001b");
      `checkd(SPercentEq, 1'b1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
