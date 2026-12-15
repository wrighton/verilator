// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An index or traversal method of a wildcard associative array is an error (IEEE 1800-2023 7.8.1,
// 7.9.4-7.9.7), also when its result is used as a value
module t;
  initial begin
    int w[*];
    int q[$];
    int x;
    int k;
    x = w.find_index() with (item > 0) [0];
    q = w.find_index() with (item > 0) [1:$];
    x = w.find_index() with (item > 0).size();
    x = int'(w.find_index() with (item > 0));
    x = $bits(w.find_index() with (item > 0));
    q = {w.find_index() with (item > 0), 5};
    x = w.find_first_index() with (item > 0) [0];
    x = int'(w.find_last_index() with (item > 0));
    q = w.unique_index;
    x = w.first(k);
    x = w.last(k);
    x = w.next(k);
    x = int'(w.prev(k));
  end
endmodule
