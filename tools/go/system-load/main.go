// Command system-load samples the tmux status line once.
package main

import (
	"encoding/json"
	"fmt"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"time"
)

func output(name string, args ...string) string {
	data, err := exec.Command(name, args...).Output()
	if err != nil {
		return ""
	}
	return string(data)
}

func read(path string) string {
	data, _ := os.ReadFile(path)
	return strings.TrimSpace(string(data))
}

func percent(line string) string {
	for _, word := range strings.Fields(line) {
		value, ok := strings.CutSuffix(strings.TrimSuffix(word, ";"), "%")
		if !ok {
			continue
		}
		if n, err := strconv.Atoi(value); err == nil && n >= 0 && n <= 100 {
			return strconv.Itoa(n)
		}
	}
	return "-"
}

func darwin() (temp, cpu, ram, battery string) {
	temp, cpu, ram = "-", "-", "-"
	var m struct {
		Temp struct {
			Avg *float64 `json:"cpu_temp_avg"`
		}
		P      [2]*float64 `json:"pcpu_usage"`
		E      [2]*float64 `json:"ecpu_usage"`
		Memory struct {
			Used  *float64 `json:"ram_usage"`
			Total float64  `json:"ram_total"`
		}
	}
	if json.Unmarshal([]byte(output("macmon", "pipe", "--samples", "1", "-i", "500")), &m) == nil {
		if m.Temp.Avg != nil {
			temp = rounded(*m.Temp.Avg)
		}
		if m.P[1] != nil && m.E[1] != nil {
			cpu = rounded(min(100, (*m.P[1]+*m.E[1])*100))
		}
		if m.Memory.Used != nil && m.Memory.Total > 0 {
			ram = rounded(*m.Memory.Used * 100 / m.Memory.Total)
		}
	}
	batt := output("pmset", "-g", "batt")
	if batt == "" {
		battery = " BAT:-"
	}
	for line := range strings.SplitSeq(batt, "\n") {
		if strings.Contains(line, "-InternalBattery") {
			if p := percent(line); p != "-" {
				battery = " BAT:" + p + "%"
			}
			break
		}
	}
	return
}

func rounded(x float64) string { return strconv.Itoa(int(math.Round(x))) }

func sample() (int64, int64) {
	var user, nice, system, idle int64
	if _, err := fmt.Sscanf(read("/proc/stat"), "cpu %d %d %d %d", &user, &nice, &system, &idle); err != nil {
		return -1, -1
	}
	return user + nice + system + idle, idle
}

func linux() (temp, cpu, ram string) {
	temp, cpu, ram = "-", "-", "-"
	start, idle := sample()
	time.Sleep(100 * time.Millisecond)
	end, rest := sample()
	delta := end - start
	busy := delta - (rest - idle)
	if start >= 0 && delta > 0 && busy >= 0 && busy <= delta {
		cpu = strconv.FormatInt(100*busy/delta, 10)
	}
	var total, avail int64
	avail = -1
	for line := range strings.SplitSeq(read("/proc/meminfo"), "\n") {
		var field string
		var kb int64
		if _, err := fmt.Sscan(line, &field, &kb); err != nil {
			continue
		}
		switch field {
		case "MemTotal:":
			total = kb
		case "MemAvailable:":
			avail = kb
		}
	}
	if total > 0 && avail >= 0 && avail <= total {
		ram = rounded(float64(total-avail) * 100 / float64(total))
	}
	zones, _ := filepath.Glob("/sys/class/thermal/thermal_zone*/type")
	for _, zone := range zones {
		if read(zone) == "x86_pkg_temp" {
			if n, err := strconv.Atoi(read(filepath.Join(filepath.Dir(zone), "temp"))); err == nil && n >= 0 {
				temp = strconv.Itoa(n / 1000)
				break
			}
		}
	}
	return
}

func main() {
	temp, cpu, ram, battery, volume := "-", "-", "-", "", "/"
	switch runtime.GOOS {
	case "darwin":
		temp, cpu, ram, battery = darwin()
		volume = "/System/Volumes/Data"
	case "linux":
		temp, cpu, ram = linux()
	}
	_, row, _ := strings.Cut(output("df", "-P", volume), "\n")
	fmt.Printf("TEMP:%2sC CPU:%2s%% RAM:%2s%% DISK:%2s%%%s\n", temp, cpu, ram, percent(row), battery)
}
