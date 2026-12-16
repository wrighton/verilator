// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef shortint words_t[$];
  typedef struct packed {
    byte hi;
    byte lo;
  } ppair_t;
  typedef ppair_t ppairs_t[$];
  typedef enum shortint {CD = 16'h6364} code_t;
  typedef code_t codes_t[$];
  typedef struct {
    byte hi;
    byte lo;
  } pair_t;
  typedef pair_t pairs_t[$];
  typedef byte b2_t[2];
  typedef b2_t b2s_t[$];
  typedef string strs_t[$];
  typedef byte bq_t[$];
  typedef bq_t bqs_t[$];

  initial begin
    automatic string s = "cd";
    automatic words_t words = words_t'(s);
    automatic ppairs_t ppairs = ppairs_t'(s);
    automatic codes_t codes = codes_t'(s);
    automatic pairs_t pairs = pairs_t'(s);
    automatic b2s_t b2s = b2s_t'(s);
    automatic strs_t strs = strs_t'(s);
    automatic bqs_t bqs = bqs_t'(s);
    automatic words_t dwords;
    // verilator lint_off CASTCONST
    void'($cast(dwords, s));
    // verilator lint_on CASTCONST
    $write("%0d %0d %0d %0d %0d %0d %0d %0d\n", words.size(), ppairs.size(), codes.size(),
           pairs.size(), b2s.size(), strs.size(), bqs.size(), dwords.size());
  end
endmodule
