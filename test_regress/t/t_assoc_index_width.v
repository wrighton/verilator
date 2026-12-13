// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Width warnings of associative array indexes
module t;
  function automatic logic [3:0] nibble(logic [3:0] value);
    return value;
  endfunction
  int intMap[int];
  int byteMap[byte];
  int longMap[longint unsigned];
  int strMap[string];
  int longKeyMap[longint];
  logic [7:0] wide8;
  logic [3:0] narrow4;
  byte b;
  int i;
  int r;
  initial begin
    // A narrower index extends to the index type without warnings
    intMap[b] = 1;
    intMap[b/3] = 2;
    r = intMap[b%5];
    intMap.delete(b ^ -1);
    r = longMap.exists(i + 1);
    // An index as wide as the index type keeps its own width warnings
    r = intMap[i + b];
    // A wider index truncates to the index type with warnings
    byteMap[i] = 3;
    r = byteMap[i + 1];
    r = byteMap.exists(i);
    byteMap.delete(i);
    // A string index keeps its own width warnings
    r = strMap[$sformatf("%0d", i + b)];
    // A narrower index gives no WIDTHEXPAND inside it, but keeps other warnings
    longKeyMap[wide8 + narrow4] = 1;
    longKeyMap[nibble(wide8)] = 2;
    // Operands sized independently of the conversion keep their own width warnings
    longKeyMap[{(wide8 == narrow4), 4'b0}] = 3;
    longKeyMap[(wide8 == narrow4)] = 4;
    r = longKeyMap.exists((wide8 == narrow4));
  end
endmodule
