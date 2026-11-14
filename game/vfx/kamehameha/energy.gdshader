shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform int layer = 0;
uniform float effect_time = 0.0;
uniform float phase = 0.0;
uniform float power : hint_range(0.2, 1.0) = 0.2;
uniform float beam_width : hint_range(0.3, 1.6) = 0.5;
uniform float bloom : hint_range(0.0, 1.0) = 0.0;
uniform float beam_length = 17.0;
uniform float beam_layer = 0.0;
uniform float shock_index = 0.0;
uniform float ground_offset = -2.5;
// When the beam starts to die down (phase seconds). 7.2 = the original demo
// timing; the game sets it from how long the child holds the push.
uniform float blast_end = 7.2;
// Size of the caster: the ball, the swirls round the body and the charge
// sparks scale with it (1 = the demo rig, ~0.5 for the child).
uniform float rig_scale = 1.0;
uniform vec4 energy_color : source_color = vec4(0.03, 0.65, 1.0, 1.0);
varying vec4 seed;
varying float particle_alpha;
// Distance along the beam, 0 at the muzzle and 1 at the tip. CylinderMesh's
// UV.y runs the other way (0 at the top = tip) and only over 0..0.5, so it
// can't be used for this: the wobble ended up pinned at the far tip and
// swinging the beam's root round the hands.
varying float beam_u;
// Along a strand / swirl: 0 tail .. 1 head.
varying float strand_s;

float hash3(vec3 p) {
 p = fract(p * 0.3183099 + vec3(0.1,0.2,0.3)); p *= 17.0;
 return fract(p.x * p.y * p.z * (p.x+p.y+p.z));
}
float noise3(vec3 p) {
 vec3 i=floor(p), f=fract(p); f=f*f*(3.0-2.0*f);
 return mix(mix(mix(hash3(i),hash3(i+vec3(1,0,0)),f.x),mix(hash3(i+vec3(0,1,0)),hash3(i+vec3(1,1,0)),f.x),f.y),mix(mix(hash3(i+vec3(0,0,1)),hash3(i+vec3(1,0,1)),f.x),mix(hash3(i+vec3(0,1,1)),hash3(i+vec3(1,1,1)),f.x),f.y),f.z);
}
float fbm(vec3 p) { return 0.57*noise3(p)+0.28*noise3(p*2.03)+0.14*noise3(p*4.1); }
float charge_amount() { return smoothstep(0.0,2.8,phase); }
float blast_amount() { return smoothstep(2.85,3.0,phase)*(1.0-smoothstep(blast_end,blast_end+0.7,phase)); }
float fade_amount() { return 1.0-smoothstep(blast_end+0.15,blast_end+1.5,phase); }
float energy_amount() { return (0.11+charge_amount()*0.89)*fade_amount()*(0.4+power*0.8); }

// The beam's slow snake, pinned at the palms (u = 0) and growing to the tip.
vec2 meander(float u) {
 float g=u*(0.35+0.65*u)*0.6;
 return vec2(sin(u*6.0-effect_time*8.0)*0.7+sin(u*15.0-effect_time*14.0+1.7)*0.3,
             cos(u*7.5-effect_time*9.5+0.8)*0.7+cos(u*18.0-effect_time*16.0)*0.25)*g*beam_width;
}

// Beam radius along it, x metres from the palms: it leaves the hands narrow
// and swells within ~2 m, then thins a little toward the tip.
float profile(float x, float u) {
 return mix(0.32,1.0,smoothstep(0.0,2.2,x))*(1.0-0.3*smoothstep(0.82,1.0,u));
}

// A point x metres down an energy strand. Stream strands fan out from the
// palms into a sheath round the beam and corkscrew along it; burst strands
// flare out in a wide cone and die within a few metres.
vec3 strand_point(float x, vec4 sd, bool burst) {
 x=max(x,0.0);
 float u=clamp(x/beam_length,0.0,1.0);
 float r;
 if(burst) { r=0.04+x*(0.12+sd.b*0.3)*(0.6+beam_width*0.8); }
 else { r=beam_width*(0.12+(0.3+sd.b*1.0)*(1.0-exp(-x*0.9)))*(1.0-0.3*smoothstep(0.82,1.0,u)); }
 float turn=sd.a>0.5?1.0:-1.0;
 float a=sd.g*43.0+turn*(x*(burst?0.5:0.32)+effect_time*2.4);
 vec3 p=vec3(x,cos(a)*r,sin(a)*r);
 p.yz+=meander(u);
 return p;
}

// A point along an aura swirl, pp 0 (far behind and round the body) .. 1
// (the palms / into the beam).
vec3 swirl_point(float pp, vec4 sd, float blast) {
 float dirsign=sd.r>0.5?1.0:-1.0;
 float rad=mix(1.15+sd.b*0.55,0.1,pow(clamp(pp,0.0,1.0),0.75))*rig_scale*1.35;
 float x=mix(-1.1-sd.b*0.7,0.3+2.6*blast,pp)*rig_scale*1.35;
 float a=sd.r*19.0+dirsign*(pp*6.283185*1.3+effect_time*2.6);
 return vec3(x,cos(a)*rad*0.85,sin(a)*rad);
}

// Camera-facing ribbon: the vertex at p on a path heading along tangent t.
vec3 ribbon(vec3 p, vec3 t, float w, float side, mat4 mv) {
 vec3 cam=(inverse(mv)*vec4(0.0,0.0,0.0,1.0)).xyz;
 vec3 across=cross(normalize(t),cam-p);
 if(length(across)<1e-5) across=vec3(0.0,1.0,0.0);
 return p+normalize(across)*(side-0.5)*w;
}

void vertex() {
 seed=COLOR; particle_alpha=1.0; beam_u=0.0; strand_s=0.0;
 float charge=charge_amount(), blast=blast_amount(), fade=fade_amount();
 if(layer==0) {
  // Ball in the cupped hands: hand-sized for the caster, and the beam takes
  // over visually once it fires.
  VERTEX *= (0.22+charge*0.78)*(0.86+power*0.3)*max(0.001,fade)*(0.6-blast*0.4)*rig_scale;
 } else if(layer==1) {
  beam_u=clamp(VERTEX.y/beam_length+0.5,0.0,1.0);
  // Sharper radial pulses + travelling kinks: the surface reads as crackling
  // energy instead of a smooth pipe.
  float ripple=1.0+sin(beam_u*53.0-effect_time*26.0+UV.x*12.0)*0.045+sin(beam_u*91.0-effect_time*37.0)*0.03+sin(beam_u*23.0-effect_time*18.0)*0.06;
  // Cylinder local Y becomes effect-local +X. Effect root rotates +X to -Z.
  float x=beam_u*beam_length*blast;
  float w=beam_width*(0.8+power*0.25)*ripple*profile(x,beam_u);
  vec3 bv=vec3(x,VERTEX.x*w,VERTEX.z*w);
  bv.yz+=meander(beam_u);
  VERTEX=bv;
 } else if(layer==2) {
  float id=seed.r*32.0;
  bool axial=id<14.0;
  float travel=fract(effect_time*(axial?1.05:0.7)+id*0.173);
  float angle=id*2.399;
  vec3 p;
  if(axial) {
   float x=max(0.0,travel*(beam_length+1.0)-(1.0-UV.x)*1.8)*blast;
   // Arcs hug the ray instead of flaring into a cone metres wide at the tip.
   float r=(0.1+x*0.025)*(0.4+mod(id,5.0)*0.17)*beam_width;
   p=vec3(x,cos(angle)*r,sin(angle)*r);
   p.yz+=meander(clamp(x/beam_length,0.0,1.0));
   particle_alpha=step(0.02,blast);
  } else {
   float r=max(0.0,travel*5.5-(1.0-UV.x)*1.2)*(0.3+charge*0.7)*fade*rig_scale;
   float tilt=(id-14.0)*0.57;
   p=vec3(cos(angle),sin(angle)*cos(tilt),sin(angle)*sin(tilt))*r;
  }
  float tick=floor(effect_time*24.0);
  p += (vec3(noise3(vec3(id,UV.x*80.0,tick)),noise3(vec3(id+8.0,UV.x*80.0,tick)),noise3(vec3(id+18.0,UV.x*80.0,tick)))-0.5)*0.09*sin(UV.x*3.14159);
  // Camera-facing strip width; direction does not rotate with time.
  p += inverse(mat3(MODELVIEW_MATRIX))*vec3(0.0,(UV.y-0.5)*(0.018+mod(id,3.0)*0.012),0.0);
  VERTEX=p;
 } else if(layer==3) {
  float angle=seed.x*6.283185;
  float cycle=fract(seed.y+effect_time*(0.15+seed.w*0.18));
  float r=cycle*(1.5+pow(seed.z,0.6)*5.5)*rig_scale;
  vec3 p=vec3(cos(angle)*r,sin(angle)*r*0.7,(seed.w-0.5)*r*1.7);
  if(seed.x>0.43 && blast>0.02) {
   float x=fract(seed.y+effect_time*(0.8+seed.w*0.8))*(beam_length+1.0)*blast;
   float rr=(0.12+seed.z*0.7)*(0.3+x*0.03)*beam_width;
   p=vec3(x,cos(angle)*rr,sin(angle)*rr);
   p.yz+=meander(clamp(x/beam_length,0.0,1.0));
  } else { p *= 0.55+0.45*energy_amount(); }
  float size=0.018+pow(seed.z,7.0)*0.07;
  VERTEX=p+inverse(mat3(MODELVIEW_MATRIX))*vec3((UV-0.5)*size,0.0);
  particle_alpha=(0.25+0.75*sin(cycle*3.14159));
 } else if(layer==4) {
  float age=phase-2.9-shock_index*0.2;
  float r=0.5+max(0.0,age)*(5.7+shock_index*0.5)*rig_scale;
  VERTEX*=r;
  particle_alpha=step(0.0,age)*(1.0-step(2.7,age))*max(0.0,1.0-age/2.7)*(0.8-shock_index*0.15)*power;
 } else if(layer==6) {
  float a=seed.x*6.283185;
  float cycle=fract(seed.y+effect_time*(0.12+seed.w*0.1));
  float radius=cycle*(2.0+seed.z*5.0)*rig_scale;
  vec3 p=vec3(cos(a)*radius,ground_offset+0.1+cycle*(0.3+seed.w*1.5)*rig_scale,sin(a)*radius);
  VERTEX=p+inverse(mat3(MODELVIEW_MATRIX))*vec3((UV-0.5)*(0.12+seed.w*0.24),0.0);
  particle_alpha=sin(cycle*3.14159)*charge*fade;
 } else if(layer==5) {
  // The glow at the palms: hugs the hands while charging, then opens into a
  // starburst when the beam leaves them.
  VERTEX=inverse(mat3(MODELVIEW_MATRIX))*vec3(VERTEX.xy,0.0)*(0.35+charge*0.35)*(1.0+blast*0.25)*mix(1.0,rig_scale,0.5);
 } else if(layer==7) {
  // Energy strands streaming out of the palms along the beam.
  bool burst=seed.r<0.24;
  float s=UV.x;
  float len=burst?0.6+seed.b*1.0:2.5+seed.b*6.0;
  float reach=burst?2.0+seed.b*1.6:beam_length;
  float span=reach+len;
  float speed=burst?7.0+seed.a*7.0:24.0+seed.a*22.0;
  float head=fract(seed.g*7.13+effect_time*speed/span)*span;
  float xr=head-len*(1.0-s);
  float x=min(xr,beam_length*blast);
  vec3 p0=strand_point(x,seed,burst);
  vec3 p1=strand_point(x+0.06,seed,burst);
  float w=(burst?0.014+seed.a*0.022:0.008+seed.a*0.02)*(0.7+beam_width*0.8);
  VERTEX=ribbon(p0,p1-p0,w*(0.35+0.65*s),UV.y,MODELVIEW_MATRIX);
  strand_s=s;
  float fadein=smoothstep(0.0,0.25,xr);
  float reach_fade=burst?1.0-smoothstep(reach*0.45,reach,xr):1.0-smoothstep(beam_length*0.85,beam_length,xr);
  particle_alpha=fadein*reach_fade*(0.45+0.55*seed.b)*step(0.02,blast)*blast;
 } else if(layer==8) {
  // Aura swirls: ribbons spiralling round the body into the hands (and on
  // into the beam once it fires).
  float s=UV.x;
  float head=fract(seed.g+effect_time*(0.45+seed.a*0.5));
  float sw=head*1.5-0.5+s*0.5;
  float pp=clamp(sw,0.0,1.0);
  vec3 p0=swirl_point(pp,seed,blast);
  vec3 p1=swirl_point(pp+0.01,seed,blast);
  float w=(0.02+0.04*(1.0-pp))*rig_scale*1.35*(0.6+seed.a*0.8);
  VERTEX=ribbon(p0,p1-p0,w*(0.3+0.7*s),UV.y,MODELVIEW_MATRIX);
  strand_s=s;
  float on=smoothstep(0.0,0.08,sw)*(1.0-smoothstep(0.92,1.0,sw));
  particle_alpha=on*(0.25+0.75*charge)*(1.0-0.45*blast)*fade;
 }
}
void fragment() {
 float strength=energy_amount();
 vec3 c=energy_color.rgb;
 float alpha=1.0;
 if(layer==0) {
  float fres=1.0-abs(dot(normalize(NORMAL),normalize(VIEW)));
  float n=fbm(vec3(UV*9.0,effect_time*2.0));
  c=mix(vec3(0.03,1.5,3.8),vec3(5.0,7.0,8.0),pow(1.0-fres,0.6))+vec3(0.1,1.0,2.0)*n*2.0;
 } else if(layer==1) {
  // A soft column of light, not a pipe: every shell fades out toward its
  // silhouette, and the outer ones are broken into speed lines racing
  // away from the palms.
  float facing=abs(dot(normalize(NORMAL),normalize(VIEW)));
  float a=UV.x*6.283185;
  float along=beam_u*beam_length;
  float flow=fbm(vec3(cos(a)*2.0,sin(a)*2.0,along*0.5-effect_time*14.0));
  float streak=smoothstep(0.42,0.85,noise3(vec3(cos(a)*6.0,sin(a)*6.0,along*0.07-effect_time*5.0+beam_layer*3.0)));
  float tip=1.0-smoothstep(0.9,1.0,beam_u);
  float base=smoothstep(0.0,0.6,along);
  if(beam_layer<0.5) {c=vec3(2.6,4.2,5.2);alpha=0.85*pow(facing,1.8)*(0.8+0.2*flow);}
  else if(beam_layer<1.5) {c=vec3(0.3,2.0,3.8);alpha=0.45*pow(facing,1.4)*(0.35+0.65*flow);}
  else {c=mix(vec3(0.02,0.45,1.5),vec3(0.4,2.4,4.0),streak);alpha=pow(facing,0.7)*(0.06+0.6*streak)*(beam_layer>2.5?0.5:0.8);}
  alpha*=tip*mix(0.5,1.0,base)*step(0.001,blast_amount());
 } else if(layer==2) {
  c=vec3(0.11,1.9,3.8);
  alpha=pow(max(0.0,sin(UV.y*3.14159)),1.4)*pow(max(0.0,sin(UV.x*3.14159)),0.65)*particle_alpha*0.85;
 } else if(layer==3) {
  float r=length(UV-0.5);
  alpha=pow(max(0.0,1.0-r*2.0),2.0)*particle_alpha;
  c=mix(vec3(0.03,0.7,2.1),vec3(1.5,3.5,4.5),pow(seed.z,4.0));
 } else if(layer==4) {
  float r=length(UV-0.5)*2.0;
  alpha=(exp(-pow((r-0.72)*80.0,2.0))*0.8+exp(-pow((r-0.72)*20.0,2.0))*0.1)*particle_alpha;
  c=vec3(0.04,1.3,2.5);
 } else if(layer==6) {
  float r=length(UV-0.5);
  alpha=pow(max(0.0,1.0-r*2.0),2.0)*particle_alpha*0.12;
  c=vec3(0.12,0.22,0.3);
 } else if(layer==5) {
  vec2 p=(UV-0.5)*2.0;float r=length(p);
  float core=exp(-r*r*55.0)*0.95;
  alpha=exp(-r*r*6.0)*0.32+core+exp(-abs(p.y)*105.0)*exp(-abs(p.x)*2.0)*0.25;
  // starburst spikes while the beam pours out of the hands
  float ang=atan(p.y,p.x);
  float spikes=pow(abs(sin(ang*5.0+effect_time*2.0)),22.0)+pow(abs(sin(ang*8.0-effect_time*1.3+1.3)),30.0)*0.7;
  alpha+=spikes*exp(-r*3.2)*0.4*blast_amount();
  c=mix(vec3(0.01,0.4,1.0),vec3(0.38,0.87,1.0),core);
 } else if(layer==7) {
  float edge=pow(max(0.0,sin(UV.y*3.14159)),1.3);
  c=mix(vec3(0.05,0.9,3.0),vec3(2.6,4.4,5.6),pow(strand_s,2.2));
  alpha=edge*pow(strand_s,1.1)*particle_alpha*0.5;
 } else if(layer==8) {
  float edge=pow(max(0.0,sin(UV.y*3.14159)),1.2);
  float shimmer=0.7+0.3*sin(UV.x*40.0-effect_time*18.0+seed.g*10.0);
  c=mix(vec3(0.1,1.1,3.2),vec3(2.2,3.8,5.0),pow(strand_s,2.0));
  alpha=edge*pow(strand_s,0.9)*shimmer*particle_alpha*0.5;
 }
 ALBEDO=c*strength;
 EMISSION=c*strength*bloom*1.5;
 ALPHA=clamp(alpha*strength,0.0,1.0);
}
