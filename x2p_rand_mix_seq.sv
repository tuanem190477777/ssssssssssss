`ifndef X2P_RAND_MIX_SEQ_SV
`define X2P_RAND_MIX_SEQ_SV

class x2p_rand_mix_seq extends x2p_burst_seq_base;
  `uvm_object_utils(x2p_rand_mix_seq)

  localparam int NUM_SLAVES = 32;
  localparam int REQUESTS_PER_SLAVE = 5;
  int unsigned expected_apb;

  function new(string name = "x2p_rand_mix_seq");
    super.new(name);
  endfunction

  protected virtual task run_scenario();
    int slave_order[NUM_SLAVES];
    bit [31:0] base_addr;
    foreach (slave_order[i]) slave_order[i] = i;
    slave_order.shuffle();
    expected_apb = 0;
    foreach (slave_order[i]) begin
      int ps = slave_order[i];
      base_addr = ps < 27 ? 32'hA400_0000 + ps * 32'h0010_0000
                          : 32'h99B0_0000 + (ps - 27) * 32'h0010_0000;
      run_one_slave(base_addr);
    end
  endtask

  protected task run_one_slave(bit [31:0] base_addr);
    burst_t burst;
    int unsigned bytes, beats, span, slots;
    bit [31:0] start_addr;
    data_t payload[];
    strobe_t strobes[];

    bytes = $urandom_range(1, 0) ? 8 : 4;
    burst = burst_t'($urandom_range(2, 0));
    beats = (burst == WRAP) ? (2 << $urandom_range(3, 0))
                            : $urandom_range(16, 1);
    span = bytes * beats;
    case (burst)
      FIXED: start_addr = base_addr + bytes * $urandom_range(1024 / bytes - 1, 0);
      INCR: begin
        slots = (1024 - span) / bytes;
        start_addr = base_addr + bytes * $urandom_range(slots, 0);
      end
      WRAP: start_addr = base_addr + span * $urandom_range(1024 / span - 1, 0)
                        + bytes * $urandom_range(beats - 1, 0);
    endcase

    payload = new[beats];
    strobes = new[beats];

    for (int request_index = 0; request_index < REQUESTS_PER_SLAVE; request_index++) begin
      // Preload all addressed bytes before any read. Finish with a readback.
      if (request_index == 0 ||
          (request_index < REQUESTS_PER_SLAVE - 1 && $urandom_range(1, 0))) begin
        foreach (payload[i]) begin
          payload[i] = {$urandom, $urandom};
          if (bytes == 4) payload[i][63:32] = 0;
          if (request_index == 0)
            strobes[i] = (bytes == 8) ? 8'hFF : 8'h0F;
          else begin
            // Keep at least one enabled byte in every APB word in this test.
            strobes[i][3:0] = 4'($urandom_range(15, 1));
            strobes[i][7:4] = (bytes == 8) ? 4'($urandom_range(15, 1)) : 4'h0;
          end
        end
        write_words(start_addr, bytes, burst, $urandom, payload, strobes);
      end
      else begin
        read_words(start_addr, bytes, burst, beats, $urandom);
      end
      expected_apb += beats * (bytes / 4);
    end
  endtask
endclass

`endif
