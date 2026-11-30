`ifndef X2P_BURST_WRAP_SEQ_SV
`define X2P_BURST_WRAP_SEQ_SV
class x2p_burst_wrap_seq extends x2p_burst_seq_base;
  `uvm_object_utils(x2p_burst_wrap_seq)
  function new(string name = "x2p_burst_wrap_seq");
    super.new(name);
  endfunction
  protected virtual task run_scenario();
    for (int bytes = 1; bytes <= 8; bytes *= 2)
      for (int beats = 2; beats <= 16; beats *= 2) begin
        int span;
        bit [31:0] region;
        span = beats * bytes;
        region = access_addr + span * $urandom_range(1024 / span - 1, 0);
        write_then_read(region, bytes, WRAP, beats, $urandom, $urandom);
        write_then_read(region + (beats-1)*bytes, bytes, WRAP, beats,
                        $urandom, $urandom);
      end
  endtask
endclass
`endif
